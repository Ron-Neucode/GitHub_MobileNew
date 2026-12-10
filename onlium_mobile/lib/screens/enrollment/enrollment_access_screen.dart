import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../config/api_config.dart';
import '../../services/data_sync_service.dart';
import 'enrollment_screen.dart';

class EnrollmentAccessScreen extends StatefulWidget {
  final bool isActive;

  const EnrollmentAccessScreen({super.key, this.isActive = true});

  @override
  State<EnrollmentAccessScreen> createState() => _EnrollmentAccessScreenState();
}

class _EnrollmentAccessScreenState extends State<EnrollmentAccessScreen>
    with WidgetsBindingObserver, DataSyncAware<EnrollmentAccessScreen> {
  Timer? _statusTimer;
  bool _isLoading = true;
  bool? _isOpen;
  bool _hasOpenedEnrollment = false;
  bool _requestInProgress = false;
  String? _closedMessage;
  String? _errorMessage;

  @override
  bool get isDataSyncActive => widget.isActive;

  @override
  void onDataSync() => _refreshAvailability();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.isActive) {
      _refreshAvailability();
    }
    _statusTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (widget.isActive) _refreshAvailability();
    });
  }

  @override
  void didUpdateWidget(covariant EnrollmentAccessScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _checkBeforeEntering();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.isActive) {
      _checkBeforeEntering();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _statusTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshAvailability() async {
    if (!mounted || !widget.isActive || _requestInProgress) return;
    _requestInProgress = true;

    if (_isOpen == null) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final response = await http
          .get(
            Uri.parse(
              '${ApiConfig.baseUrl}/api/enrollment-availability/status',
            ),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) {
        throw FormatException(
          _responseMessage(response.body) ??
              'Could not check enrollment availability (${response.statusCode}).',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map || decoded['isOpen'] is! bool) {
        throw const FormatException(
          'The server returned invalid enrollment availability data.',
        );
      }

      final closedMessage = decoded['closedMessage']?.toString().trim();
      if (!mounted) return;
      setState(() {
        _isOpen = decoded['isOpen'] as bool;
        if (_isOpen == true) _hasOpenedEnrollment = true;
        _closedMessage = closedMessage == null || closedMessage.isEmpty
            ? null
            : closedMessage;
        _errorMessage = null;
        _isLoading = false;
      });
    } on FormatException catch (error) {
      _setAvailabilityError(error.message);
    } on TimeoutException {
      _setAvailabilityError(
        'Checking enrollment availability timed out. Please try again.',
      );
    } catch (error) {
      _setAvailabilityError('Could not check enrollment availability: $error');
    } finally {
      _requestInProgress = false;
    }
  }

  void _checkBeforeEntering() {
    if (!mounted || !widget.isActive) return;
    _refreshAvailability();
  }

  String? _responseMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) return decoded['message']?.toString();
    } on FormatException {
      return null;
    }
    return null;
  }

  void _setAvailabilityError(String message) {
    if (!mounted) return;
    setState(() {
      _isOpen = false;
      _errorMessage = message;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_hasOpenedEnrollment) {
      return IndexedStack(
        index: _isOpen == true && _errorMessage == null ? 0 : 1,
        children: [const EnrollmentScreen(), _buildAvailabilityScreen()],
      );
    }

    return _buildAvailabilityScreen();
  }

  Widget _buildAvailabilityScreen() {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Enrollment'),
        actions: [
          IconButton(
            onPressed: _isLoading ? null : _refreshAvailability,
            tooltip: 'Refresh enrollment status',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _isLoading
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _errorMessage == null
                          ? Icons.event_busy_outlined
                          : Icons.error_outline,
                      size: 52,
                      color: _errorMessage == null
                          ? Colors.blueGrey
                          : Colors.red,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      _errorMessage ??
                          _closedMessage ??
                          'Enrollment is currently closed.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        onPressed: _refreshAvailability,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Try again'),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}
