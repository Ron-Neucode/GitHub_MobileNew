import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import 'package:signalr_netcore/signalr_client.dart';

import '../config/api_config.dart';

class DataSyncService extends ChangeNotifier with WidgetsBindingObserver {
  HubConnection? _connection;
  Timer? _retryTimer;
  Timer? _changeDebounce;
  String? _token;
  int _generation = 0;
  int? _connectingGeneration;
  bool _disposed = false;

  DataSyncService() {
    WidgetsBinding.instance.addObserver(this);
  }

  void updateToken(String? token) {
    final normalizedToken = token?.trim();
    final nextToken = normalizedToken == null || normalizedToken.isEmpty
        ? null
        : normalizedToken;
    if (nextToken == _token) return;

    _token = nextToken;
    final generation = ++_generation;
    _connectingGeneration = null;
    _retryTimer?.cancel();

    final oldConnection = _connection;
    _connection = null;
    if (oldConnection != null) {
      unawaited(_stopConnection(oldConnection));
    }

    if (nextToken != null) {
      unawaited(_connect(generation, nextToken));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _token == null) return;

    if (_connection == null) {
      unawaited(_connect(_generation, _token!));
    }
    _scheduleDataChange();
  }

  Future<void> _connect(int generation, String token) async {
    if (_disposed ||
        generation != _generation ||
        token != _token ||
        _connection != null ||
        _connectingGeneration == generation) {
      return;
    }

    _connectingGeneration = generation;
    HubConnection? connection;
    try {
      final newConnection = HubConnectionBuilder()
          .withUrl(
            '${ApiConfig.baseUrl}/api/hubs/data-sync',
            options: HttpConnectionOptions(
              accessTokenFactory: () async => token,
            ),
          )
          .withAutomaticReconnect()
          .build();
      connection = newConnection;
      _connection = newConnection;

      newConnection.on('DataChanged', (_) => _scheduleDataChange());
      newConnection.onreconnected(({connectionId}) => _scheduleDataChange());
      newConnection.onclose(({error}) {
        if (error != null) {
          debugPrint('Data sync connection closed: $error');
        }
        if (generation == _generation && token == _token) {
          if (identical(_connection, newConnection)) _connection = null;
          _scheduleReconnect(generation, token);
        }
      });

      await newConnection.start();
      if (_disposed || generation != _generation || token != _token) {
        await _stopConnection(newConnection);
        return;
      }
      _scheduleDataChange();
    } catch (error) {
      if (connection != null) {
        if (identical(_connection, connection)) _connection = null;
        await _stopConnection(connection);
      }
      if (!_disposed && generation == _generation && token == _token) {
        debugPrint('Could not connect to data sync hub: $error');
        _scheduleReconnect(generation, token);
      }
    } finally {
      if (_connectingGeneration == generation) {
        _connectingGeneration = null;
      }
    }
  }

  void _scheduleReconnect(int generation, String token) {
    if (_retryTimer?.isActive == true) return;
    _retryTimer = Timer(const Duration(seconds: 10), () {
      _retryTimer = null;
      unawaited(_connect(generation, token));
    });
  }

  void _scheduleDataChange() {
    _changeDebounce?.cancel();
    _changeDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!_disposed) notifyListeners();
    });
  }

  Future<void> _stopConnection(HubConnection connection) async {
    try {
      await connection.stop();
    } catch (error) {
      debugPrint('Could not stop data sync connection: $error');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _retryTimer?.cancel();
    _changeDebounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    final connection = _connection;
    _connection = null;
    if (connection != null) unawaited(_stopConnection(connection));
    super.dispose();
  }
}

mixin DataSyncAware<T extends StatefulWidget> on State<T> {
  DataSyncService? _dataSyncService;

  bool get isDataSyncActive => true;

  void onDataSync();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final service = context.read<DataSyncService?>();
    if (identical(service, _dataSyncService)) return;

    _dataSyncService?.removeListener(_handleDataSync);
    _dataSyncService = service;
    service?.addListener(_handleDataSync);
  }

  void _handleDataSync() {
    if (mounted && isDataSyncActive) onDataSync();
  }

  @override
  void dispose() {
    _dataSyncService?.removeListener(_handleDataSync);
    super.dispose();
  }
}
