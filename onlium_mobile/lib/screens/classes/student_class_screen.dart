import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/auth_provider.dart';
import '../../services/portal_service.dart';

class StudentClassScreen extends StatefulWidget {
  const StudentClassScreen({super.key});

  @override
  State<StudentClassScreen> createState() => _StudentClassScreenState();
}

class _StudentClassScreenState extends State<StudentClassScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  List<Map<String, dynamic>> _announcements = [];
  List<Map<String, dynamic>> _materials = [];
  List<Map<String, dynamic>> _calendarEvents = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final token = context.read<AuthProvider>().token;
    if (token == null || token.isEmpty) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Your session has expired. Please sign in again.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final results = await Future.wait([
        PortalService.getStudentAnnouncements(token),
        PortalService.getStudentMaterials(token),
        PortalService.getSchoolCalendarEvents(token),
      ]);
      if (!mounted) return;
      final events = results[2]
        ..sort((first, second) {
          final firstDate =
              DateTime.tryParse(first['eventDate']?.toString() ?? '') ??
              DateTime(9999);
          final secondDate =
              DateTime.tryParse(second['eventDate']?.toString() ?? '') ??
              DateTime(9999);
          return firstDate.compareTo(secondDate);
        });
      setState(() {
        _announcements = results[0];
        _materials = results[1];
        _calendarEvents = events;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = error.toString();
      });
    }
  }

  String _dateLabel(dynamic value) {
    if (value == null || value.toString().isEmpty) return 'No event date';
    final date = DateTime.tryParse(value.toString());
    if (date == null) return value.toString();
    return '${date.month}/${date.day}/${date.year}';
  }

  Future<void> _openMaterial(Map<String, dynamic> material) async {
    final token = context.read<AuthProvider>().token;
    if (token == null || token.isEmpty) return;

    final url = material['url']?.toString() ?? '';
    try {
      final fileName = material['originalFileName']?.toString();
      if (fileName != null && fileName.isNotEmpty) {
        await PortalService.saveStudentMaterial(
          token,
          id: material['id'].toString(),
          fileName: fileName,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Material saved successfully.')),
          );
        }
        return;
      }

      final uri = Uri.tryParse(url);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        throw const PortalServiceException(
          'This material has an invalid or insecure URL.',
        );
      }
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened)
        throw const PortalServiceException('Could not open this material.');
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('My Classes'),
          actions: [
            IconButton(
              onPressed: _isLoading ? null : _load,
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.campaign_outlined), text: 'Announcements'),
              Tab(icon: Icon(Icons.folder_outlined), text: 'Materials'),
              Tab(icon: Icon(Icons.calendar_month_outlined), text: 'Calendar'),
            ],
          ),
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null
            ? _ErrorState(message: _errorMessage!, onRetry: _load)
            : TabBarView(
                children: [
                  _buildAnnouncements(),
                  _buildMaterials(),
                  _buildCalendar(),
                ],
              ),
      ),
    );
  }

  Widget _buildAnnouncements() {
    if (_announcements.isEmpty) {
      return const _EmptyState(
        icon: Icons.campaign_outlined,
        message: 'No class announcements yet.',
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _announcements.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final item = _announcements[index];
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item['title']?.toString() ?? 'Announcement',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${item['subjectCode'] ?? ''} ${item['sectionCode'] ?? ''}'
                        .trim(),
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  if (item['description'] != null) ...[
                    const SizedBox(height: 10),
                    Text(item['description'].toString()),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    _dateLabel(item['eventDate']),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMaterials() {
    if (_materials.isEmpty) {
      return const _EmptyState(
        icon: Icons.folder_open_outlined,
        message: 'No class materials have been shared yet.',
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _materials.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final item = _materials[index];
          final fileName = item['originalFileName']?.toString();
          final isFile = fileName != null && fileName.isNotEmpty;
          return Card(
            child: ListTile(
              leading: Icon(isFile ? Icons.description_outlined : Icons.link),
              title: Text(item['title']?.toString() ?? 'Class material'),
              subtitle: Text(
                [
                  '${item['subjectCode'] ?? ''} ${item['sectionCode'] ?? ''}'
                      .trim(),
                  if (item['description'] != null &&
                      item['description'].toString().isNotEmpty)
                    item['description'].toString(),
                  if (isFile) fileName,
                ].where((part) => part.isNotEmpty).join('\n'),
              ),
              isThreeLine: true,
              trailing: const Icon(Icons.open_in_new),
              onTap: () => _openMaterial(item),
            ),
          );
        },
      ),
    );
  }

  Widget _buildCalendar() {
    if (_calendarEvents.isEmpty) {
      return const _EmptyState(
        icon: Icons.calendar_month_outlined,
        message: 'No school calendar events are scheduled.',
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _calendarEvents.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final event = _calendarEvents[index];
          final date = DateTime.tryParse(event['eventDate']?.toString() ?? '');
          final eventTime = event['isAllDay'] == true
              ? 'All day'
              : [event['startTime']?.toString(), event['endTime']?.toString()]
                    .where((value) => value != null && value.isNotEmpty)
                    .join(' - ');
          final classLabel = [
            event['subjectCode']?.toString(),
            event['sectionCode']?.toString(),
          ].where((value) => value != null && value.isNotEmpty).join(' • ');
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event['title']?.toString() ?? 'Calendar event',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${_dateLabel(date?.toIso8601String())}${eventTime.isEmpty ? '' : ' • $eventTime'}',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  if (classLabel.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      classLabel,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ],
                  if ((event['description']?.toString().trim().isNotEmpty ??
                      false)) ...[
                    const SizedBox(height: 10),
                    Text(event['description'].toString()),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String message;

  const _EmptyState({required this.icon, required this.message});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: Colors.blueGrey),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
        ],
      ),
    ),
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
          const Icon(Icons.error_outline, size: 42, color: Colors.red),
          const SizedBox(height: 10),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}
