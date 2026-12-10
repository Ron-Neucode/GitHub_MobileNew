import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/data_sync_service.dart';
import '../../services/portal_service.dart';

class PaymentReceiptScreen extends StatefulWidget {
  const PaymentReceiptScreen({super.key});

  @override
  State<PaymentReceiptScreen> createState() => _PaymentReceiptScreenState();
}

class _PaymentReceiptScreenState extends State<PaymentReceiptScreen>
    with DataSyncAware<PaymentReceiptScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  Set<String> _uploading = {};
  List<Map<String, dynamic>> _applications = [];
  List<Map<String, dynamic>> _paymentRequests = [];

  @override
  void onDataSync() {
    if (!_isLoading && _uploading.isEmpty) _load();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final token = context.read<AuthProvider>().token;
    if (token == null || token.isEmpty) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Your session has expired. Please sign in again.';
      });
      return;
    }

    try {
      final results = await Future.wait([
        PortalService.getStudentApplications(token),
        PortalService.getPaymentRequests(token),
      ]);
      if (!mounted) return;
      setState(() {
        _applications = results[0];
        _paymentRequests = results[1];
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.toString();
        _isLoading = false;
      });
    }
  }

  String _status(Map<String, dynamic> item) =>
      item['status']?.toString() ?? 'Unknown';

  Map<String, dynamic>? _requestFor(String applicationId) {
    final matches =
        _paymentRequests
            .where(
              (request) =>
                  request['applicationId']?.toString() == applicationId,
            )
            .toList()
          ..sort((a, b) {
            final aDate =
                DateTime.tryParse(a['submittedAt']?.toString() ?? '') ??
                DateTime.fromMillisecondsSinceEpoch(0);
            final bDate =
                DateTime.tryParse(b['submittedAt']?.toString() ?? '') ??
                DateTime.fromMillisecondsSinceEpoch(0);
            return bDate.compareTo(aDate);
          });
    return matches.isEmpty ? null : matches.first;
  }

  bool _isApprovedApplication(Map<String, dynamic> application) =>
      _status(application).trim().toLowerCase() == 'approved';

  bool _canUpload(Map<String, dynamic>? request) {
    if (request == null) return true;
    return _status(request).trim().toLowerCase() == 'rejected';
  }

  Future<void> _uploadReceipt(Map<String, dynamic> application) async {
    final applicationId = application['id']?.toString();
    final token = context.read<AuthProvider>().token;
    if (applicationId == null || token == null) return;

    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'pdf'],
    );
    if (picked.isEmpty) return;
    final file = picked.first;

    setState(() => _uploading = {..._uploading, applicationId});
    try {
      await PortalService.uploadPaymentReceipt(
        token,
        applicationId: applicationId,
        file: file,
      );
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Receipt submitted for verification.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) {
        setState(() => _uploading = {..._uploading}..remove(applicationId));
      }
    }
  }

  Future<void> _downloadReceipt(Map<String, dynamic> request) async {
    final token = context.read<AuthProvider>().token;
    final requestId = request['id']?.toString();
    if (token == null || requestId == null) return;
    try {
      await PortalService.savePaymentReceipt(
        token,
        paymentRequestId: requestId,
        fileName: request['originalFileName']?.toString() ?? 'receipt',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Receipt saved successfully.')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  String _termLabel(Map<String, dynamic> application) {
    final semester = switch (application['semester']?.toString()) {
      '1' => '1st Semester',
      '2' => '2nd Semester',
      '3' => 'Summer',
      _ => 'Semester',
    };
    return '${application['programCode'] ?? 'Program'} • Year ${application['yearLevel'] ?? '-'} • $semester';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Payment Receipts'),
        actions: [
          IconButton(
            onPressed: _isLoading ? null : _load,
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
          ? _ErrorState(message: _errorMessage!, onRetry: _load)
          : RefreshIndicator(
              onRefresh: _load,
              child: _applications.isEmpty
                  ? const _EmptyState(
                      message: 'No enrollment applications are available.',
                    )
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        const Text(
                          'Upload a JPG, PNG, or PDF receipt (up to 5 MB) for an approved enrollment application. The receipt will be reviewed by the school.',
                        ),
                        const SizedBox(height: 12),
                        ..._applications.map(_buildApplicationCard),
                      ],
                    ),
            ),
    );
  }

  Widget _buildApplicationCard(Map<String, dynamic> application) {
    final applicationId = application['id']?.toString();
    final request = applicationId == null ? null : _requestFor(applicationId);
    final canUpload =
        _isApprovedApplication(application) && _canUpload(request);
    final adminComment = request?['adminReviewComment']?.toString();

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _termLabel(application),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              'Application status: ${_status(application)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (request != null) ...[
              const SizedBox(height: 10),
              Text(
                'Receipt status: ${_status(request)}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              if ((request['originalFileName']?.toString().isNotEmpty ?? false))
                Text('File: ${request['originalFileName']}'),
              if ((adminComment?.trim().isNotEmpty ?? false)) ...[
                const SizedBox(height: 6),
                Text('Review comment: $adminComment'),
              ],
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => _downloadReceipt(request),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Download receipt'),
                ),
              ),
            ],
            if (canUpload)
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _uploading.contains(applicationId)
                      ? null
                      : () => _uploadReceipt(application),
                  icon: _uploading.contains(applicationId)
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.upload_file),
                  label: Text(
                    request == null
                        ? 'Upload payment receipt'
                        : 'Resubmit receipt',
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final String message;

  const _EmptyState({required this.message});

  @override
  Widget build(BuildContext context) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    children: [
      SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.65,
        child: Center(child: Text(message, textAlign: TextAlign.center)),
      ),
    ],
  );
}

class _ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorState({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}
