import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../../config/api_config.dart';
import '../../providers/auth_provider.dart';
import '../../services/data_sync_service.dart';
import '../../services/portal_service.dart';
import '../../theme/app_theme.dart';
import '../enrollment/enrollment_access_screen.dart';
import 'payment_receipt_screen.dart';

class AppointmentScreen extends StatefulWidget {
  const AppointmentScreen({super.key, this.isActive = true});

  final bool isActive;

  @override
  State<AppointmentScreen> createState() => _AppointmentScreenState();
}

class _AppointmentScreenState extends State<AppointmentScreen>
    with DataSyncAware<AppointmentScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  String? _applicationDataError;
  String? _paymentDataError;
  bool _paymentRequestsLoaded = false;
  List<Map<String, dynamic>> _appointments = [];
  List<Map<String, dynamic>> _applications = [];
  List<Map<String, dynamic>> _paymentRequests = [];
  final Set<String> _uploadingApplications = {};

  @override
  bool get isDataSyncActive => widget.isActive;

  @override
  void onDataSync() {
    if (!_isLoading && _uploadingApplications.isEmpty) _loadAppointments();
  }

  @override
  void initState() {
    super.initState();

    if (widget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadAppointments();
      });
    }
  }

  @override
  void didUpdateWidget(covariant AppointmentScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.isActive) _loadAppointments();
      });
    }
  }

  Future<void> _loadAppointments() async {
    if (!mounted) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _applicationDataError = null;
      _paymentDataError = null;
      _applications = [];
      _paymentRequests = [];
      _paymentRequestsLoaded = false;
    });

    try {
      final authProvider = context.read<AuthProvider>();
      final token = authProvider.token;

      if (token == null || token.isEmpty) {
        if (!mounted) return;

        setState(() {
          _appointments = [];
          _errorMessage = 'Your session has expired. Please log in again.';
          _isLoading = false;
        });
        return;
      }

      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/api/Appointments/mine'),
        headers: {
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );

      if (!mounted) return;

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is! List) {
          throw const FormatException(
            'The server returned an invalid appointment list.',
          );
        }

        setState(() {
          _appointments = decoded
              .map((item) => Map<String, dynamic>.from(item as Map))
              .toList();
          _errorMessage = null;
          _isLoading = false;
        });
      } else if (response.statusCode == 401) {
        setState(() {
          _appointments = [];
          _errorMessage = 'Your session has expired. Please log in again.';
          _isLoading = false;
        });
        return;
      } else {
        final serverMessage = _extractMessage(response.body);
        setState(() {
          _appointments = [];
          _errorMessage =
              serverMessage ??
              'Failed to load appointments. Status: ${response.statusCode}.';
          _isLoading = false;
        });
        return;
      }

      try {
        final applications = await PortalService.getStudentApplications(token);
        if (!mounted) return;
        setState(() {
          _applications = applications;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _applicationDataError =
              'Application details could not be loaded. Pull to refresh and try again.';
        });
      }

      try {
        final paymentRequests = await PortalService.getPaymentRequests(token);
        if (!mounted) return;
        setState(() {
          _paymentRequests = paymentRequests;
          _paymentRequestsLoaded = true;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _paymentDataError =
              'Payment details could not be loaded. Pull to refresh and try again.';
        });
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _appointments = [];
        _errorMessage = 'Unable to connect to the server: $e';
        _isLoading = false;
      });
    }
  }

  String? _extractMessage(String body) {
    try {
      final decoded = jsonDecode(body);

      if (decoded is Map<String, dynamic>) {
        return decoded['message']?.toString();
      }

      return null;
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic>? get _latestAppointment {
    if (_appointments.isEmpty) return null;

    final sorted = [..._appointments];

    sorted.sort((a, b) {
      final aDate =
          DateTime.tryParse(a['appointmentDate']?.toString() ?? '') ??
          DateTime(1900);

      final bDate =
          DateTime.tryParse(b['appointmentDate']?.toString() ?? '') ??
          DateTime(1900);

      return bDate.compareTo(aDate);
    });

    return sorted.first;
  }

  String _statusLabel(String status) {
    switch (status.trim().toLowerCase()) {
      case 'scheduled':
        return 'Appointment Scheduled';
      case 'paymentconfirmed':
      case 'payment confirmed':
        return 'Payment Confirmed';
      case 'completed':
        return 'Enrollment Completed';
      case 'cancelled':
        return 'Appointment Cancelled';
      default:
        return status.isEmpty ? 'Unknown Status' : status;
    }
  }

  String _statusMessage(String status) {
    switch (status.trim().toLowerCase()) {
      case 'scheduled':
        return 'Please proceed to the school on your scheduled appointment date and pay your required downpayment for this semester.';
      case 'paymentconfirmed':
      case 'payment confirmed':
        return 'Your payment has been confirmed. Please wait while your enrollment is being finalized.';
      case 'completed':
        return 'You are now officially enrolled. Your study load can now be released.';
      case 'cancelled':
        return 'Your appointment has been cancelled. Please wait for further instructions or contact the administrator.';
      default:
        return 'Please wait for further instructions from the administrator.';
    }
  }

  Color _statusColor(String status) {
    switch (status.trim().toLowerCase()) {
      case 'scheduled':
        return Colors.orange;
      case 'paymentconfirmed':
      case 'payment confirmed':
        return AppColors.cerulean;
      case 'completed':
        return Colors.green;
      case 'cancelled':
        return Colors.red;
      default:
        return Colors.blueGrey;
    }
  }

  IconData _statusIcon(String status) {
    switch (status.trim().toLowerCase()) {
      case 'scheduled':
        return Icons.event_available_rounded;
      case 'paymentconfirmed':
      case 'payment confirmed':
        return Icons.payments_rounded;
      case 'completed':
        return Icons.verified_rounded;
      case 'cancelled':
        return Icons.cancel_rounded;
      default:
        return Icons.info_outline_rounded;
    }
  }

  String _formatDateTime(dynamic value) {
    if (value == null) return 'Not scheduled';

    final raw = value.toString();
    final parsed = DateTime.tryParse(raw);

    if (parsed == null) return raw;

    final hour = parsed.hour == 0
        ? 12
        : parsed.hour > 12
        ? parsed.hour - 12
        : parsed.hour;

    final minute = parsed.minute.toString().padLeft(2, '0');
    final period = parsed.hour >= 12 ? 'PM' : 'AM';

    final month = parsed.month.toString().padLeft(2, '0');
    final day = parsed.day.toString().padLeft(2, '0');

    return '${parsed.year}-$month-$day $hour:$minute $period';
  }

  Map<String, dynamic>? _paymentRequest(String applicationId) {
    final matches = _paymentRequests
        .where(
          (request) => request['applicationId']?.toString() == applicationId,
        )
        .toList();
    if (matches.isEmpty) return null;
    matches.sort((a, b) {
      final aDate =
          DateTime.tryParse(a['submittedAt']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final bDate =
          DateTime.tryParse(b['submittedAt']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return bDate.compareTo(aDate);
    });
    return matches.first;
  }

  Future<void> _uploadReceipt(String applicationId) async {
    final token = context.read<AuthProvider>().token;
    if (token == null || token.isEmpty) return;

    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'pdf'],
    );
    if (picked.isEmpty) return;

    setState(() => _uploadingApplications.add(applicationId));
    try {
      await PortalService.uploadPaymentReceipt(
        token,
        applicationId: applicationId,
        file: picked.first,
      );
      await _loadAppointments();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Payment receipt submitted for review.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) {
        setState(() => _uploadingApplications.remove(applicationId));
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
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Payment receipt saved successfully.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Widget _buildInfoRow({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppColors.cerulean, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.black54,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  style: const TextStyle(
                    color: Colors.black87,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderCard() {
    final authProvider = context.watch<AuthProvider>();
    final fullName = authProvider.fullName ?? '';
    final email = authProvider.email ?? '';
    final latestAppointment = _latestAppointment;
    final hasApprovedApplication = _applications.any(
      (application) =>
          application['status']?.toString().trim().toLowerCase() == 'approved',
    );

    final status = latestAppointment?['status']?.toString() ?? '';
    final hasAppointment = latestAppointment != null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: hasAppointment
                    ? _statusColor(status)
                    : AppColors.cerulean,
                child: Icon(
                  hasAppointment
                      ? _statusIcon(status)
                      : Icons.event_note_rounded,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasAppointment
                          ? _statusLabel(status)
                          : hasApprovedApplication
                          ? 'Application Approved'
                          : _applicationDataError != null
                          ? 'Appointment Status Unavailable'
                          : 'No Appointment Yet',
                      style: const TextStyle(
                        color: Color(0xFF102A43),
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      hasAppointment
                          ? 'Your appointment details are available below.'
                          : hasApprovedApplication
                          ? 'Your payment details are available below.'
                          : _applicationDataError != null
                          ? 'Application details could not be loaded. Pull to refresh and try again.'
                          : 'Your appointment will appear here once scheduled by the administrator.',
                      style: const TextStyle(
                        color: Color(0xFF627D98),
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Divider(),
          const SizedBox(height: 10),
          _buildInfoRow(
            icon: Icons.person_outline_rounded,
            label: 'Signed in as',
            value: fullName.isNotEmpty ? fullName : 'Student',
          ),
          _buildInfoRow(
            icon: Icons.email_outlined,
            label: 'Email',
            value: email.isNotEmpty ? email : 'Not available',
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyAppointmentCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.orange.withValues(alpha: 0.35)),
      ),
      child: Column(
        children: [
          Icon(Icons.event_busy_rounded, size: 58, color: Colors.orange[700]),
          const SizedBox(height: 14),
          const Text(
            'No Appointment Scheduled Yet',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF102A43),
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Your appointment will appear here after the administrator approves your application and schedules your visit to school.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF334E68),
              fontSize: 14,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const EnrollmentAccessScreen(),
                  ),
                );
              },
              icon: const Icon(Icons.assignment_rounded),
              label: const Text('Go to Enrollment'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.cerulean,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.red[50],
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.red[200]!),
      ),
      child: Column(
        children: [
          Icon(Icons.error_outline_rounded, size: 58, color: Colors.red[600]),
          const SizedBox(height: 14),
          const Text(
            'Unable to Load Appointment',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.red,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _errorMessage ?? 'Something went wrong.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.red,
              fontSize: 14,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 18),
          ElevatedButton.icon(
            onPressed: _loadAppointments,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildAppointmentCard(Map<String, dynamic> appointment) {
    final status = appointment['status']?.toString() ?? 'Scheduled';
    final color = _statusColor(status);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.35)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.07),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: color,
                child: Icon(_statusIcon(status), color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _statusLabel(status),
                  style: TextStyle(
                    color: color,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),

          _buildInfoRow(
            icon: Icons.calendar_today_rounded,
            label: 'Date and Time',
            value: _formatDateTime(appointment['appointmentDate']),
          ),
          _buildInfoRow(
            icon: Icons.location_on_outlined,
            label: 'Location',
            value: appointment['location']?.toString() ?? 'School Campus',
          ),
          _buildInfoRow(
            icon: Icons.info_outline_rounded,
            label: 'Status',
            value: _statusLabel(status),
          ),
          _buildInfoRow(
            icon: Icons.notes_rounded,
            label: 'Notes',
            value:
                appointment['notes']?.toString() ??
                'Please proceed to the school to complete your enrollment.',
          ),

          const SizedBox(height: 10),

          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.09),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: color.withValues(alpha: 0.25)),
            ),
            child: Text(
              _statusMessage(status),
              style: const TextStyle(
                color: Colors.black87,
                fontSize: 14,
                height: 1.45,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentRecordCard(Map<String, dynamic> application) {
    final applicationId = application['id']?.toString();
    if (applicationId == null || applicationId.isEmpty) {
      return const SizedBox.shrink();
    }

    final request = _paymentRequest(applicationId);
    final requestStatus =
        request?['status']?.toString().trim().toLowerCase() ?? '';
    final canUpload =
        _paymentRequestsLoaded &&
        (request == null || requestStatus == 'rejected');
    final isUploading = _uploadingApplications.contains(applicationId);
    final reviewComment =
        request?['adminReviewComment']?.toString().trim() ?? '';
    final term = [
      application['programCode']?.toString(),
      application['yearLevel'] == null
          ? null
          : 'Year ${application['yearLevel']}',
      application['semester']?.toString(),
    ].whereType<String>().where((value) => value.isNotEmpty).join(' • ');

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: request == null
              ? Colors.orange.withValues(alpha: 0.35)
              : AppColors.cerulean.withValues(alpha: 0.35),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.receipt_long_rounded,
                color: AppColors.cerulean,
                size: 22,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Payment Record',
                  style: TextStyle(
                    color: Color(0xFF102A43),
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (term.isNotEmpty)
                Flexible(
                  child: Text(
                    term,
                    textAlign: TextAlign.end,
                    style: const TextStyle(color: Colors.black54, fontSize: 12),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            request == null
                ? _paymentRequestsLoaded
                      ? 'Receipt Status: Not submitted'
                      : 'Receipt Status: Unavailable'
                : 'Receipt Status: ${request['status']?.toString() ?? 'Pending'}',
            style: const TextStyle(
              color: Colors.black87,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (request != null) ...[
            if ((request['originalFileName']?.toString().isNotEmpty ?? false))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'File: ${request['originalFileName']}',
                  style: const TextStyle(color: Colors.black54),
                ),
              ),
            if ((request['submittedAt']?.toString().isNotEmpty ?? false))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Submitted: ${_formatDateTime(request['submittedAt'])}',
                  style: const TextStyle(color: Colors.black54),
                ),
              ),
            if (reviewComment.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Review: $reviewComment',
                  style: const TextStyle(color: Colors.black87, height: 1.35),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _downloadReceipt(request),
                icon: const Icon(Icons.download_outlined),
                label: const Text('View / Download'),
              ),
            ),
          ],
          if (canUpload)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: isUploading
                    ? null
                    : () => _uploadReceipt(applicationId),
                icon: isUploading
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.upload_file_rounded),
                label: Text(
                  request == null
                      ? 'Submit Payment Receipt'
                      : 'Resubmit Payment Receipt',
                ),
              ),
            )
          else if (requestStatus == 'pending')
            const Text(
              'Your receipt is submitted and awaiting review.',
              style: TextStyle(color: Colors.black54),
            )
          else if (requestStatus == 'approved')
            const Text(
              'Your payment receipt has been approved.',
              style: TextStyle(
                color: Colors.green,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBodyContent() {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.only(top: 80),
        child: Center(
          child: CircularProgressIndicator(color: AppColors.cerulean),
        ),
      );
    }

    if (_errorMessage != null) {
      return _buildErrorCard();
    }

    final approvedApplications = _applications.where((application) {
      return application['status']?.toString().trim().toLowerCase() ==
          'approved';
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_appointments.isEmpty &&
            approvedApplications.isEmpty &&
            _applicationDataError == null)
          _buildEmptyAppointmentCard()
        else if (_appointments.isNotEmpty)
          ..._appointments.map(
            (appointment) => Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: _buildAppointmentCard(appointment),
            ),
          ),
        if (approvedApplications.isNotEmpty) ...[
          const SizedBox(height: 8),
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text(
              'Payment Records',
              style: TextStyle(
                color: Color(0xFF102A43),
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          ...approvedApplications.map(_buildPaymentRecordCard),
        ],
        if (_paymentDataError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _paymentDataError!,
              style: const TextStyle(color: Colors.red),
            ),
          ),
        if (_applicationDataError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _applicationDataError!,
              style: const TextStyle(color: Colors.red),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: const Text('Appointment'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            tooltip: 'Payment record',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const PaymentReceiptScreen()),
            ),
            icon: const Icon(Icons.receipt_long_outlined),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _isLoading ? null : _loadAppointments,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadAppointments,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              _buildHeaderCard(),
              const SizedBox(height: 16),
              _buildBodyContent(),
            ],
          ),
        ),
      ),
    );
  }
}
