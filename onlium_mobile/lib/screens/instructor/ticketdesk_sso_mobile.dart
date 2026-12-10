import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

Future<void> openTicketDeskSso(
  BuildContext context,
  Uri baseUri,
  String token,
) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => _TicketDeskSsoScreen(baseUri: baseUri, token: token),
  ),
);

class _TicketDeskSsoScreen extends StatefulWidget {
  const _TicketDeskSsoScreen({required this.baseUri, required this.token});

  final Uri baseUri;
  final String token;

  @override
  State<_TicketDeskSsoScreen> createState() => _TicketDeskSsoScreenState();
}

class _TicketDeskSsoScreenState extends State<_TicketDeskSsoScreen> {
  late final WebViewController _controller;
  String? _error;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      _controller = WebViewController();
      await _controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await _controller.setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (mounted) setState(() => _isLoading = false);
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == false || !mounted) return;
            setState(() {
              _error = error.description;
              _isLoading = false;
            });
          },
        ),
      );
      await _controller.loadRequest(
        widget.baseUri.resolve('/auth/onlium'),
        method: LoadRequestMethod.post,
        headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
        body: Uint8List.fromList(
          utf8.encode('token=${Uri.encodeQueryComponent(widget.token)}'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('TicketDesk')),
    body: _error != null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Could not open TicketDesk: $_error'),
            ),
          )
        : Stack(
            children: [
              WebViewWidget(controller: _controller),
              if (_isLoading) const Center(child: CircularProgressIndicator()),
            ],
          ),
  );
}
