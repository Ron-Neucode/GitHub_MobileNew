import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/auth_provider.dart';
import '../../services/data_sync_service.dart';
import '../../services/portal_service.dart';
import '../../theme/app_theme.dart';
import 'instructor_issue_reports_screen.dart';

class InstructorDashboardScreen extends StatefulWidget {
  const InstructorDashboardScreen({super.key});

  @override
  State<InstructorDashboardScreen> createState() =>
      _InstructorDashboardScreenState();
}

class _InstructorDashboardScreenState extends State<InstructorDashboardScreen>
    with DataSyncAware<InstructorDashboardScreen> {
  static const _brandColor = AppColors.cerulean;
  static const _pageColor = AppColors.canvas;

  int _tab = 0;
  bool _allowPop = false;
  bool _isLoading = true;
  bool _isAttendanceLoading = false;
  bool _isSaving = false;
  String? _errorMessage;
  String? _attendanceError;
  String? _selectedClassId;
  DateTime _attendanceDate = DateTime.now();
  List<Map<String, dynamic>> _classes = [];
  List<Map<String, dynamic>> _attendance = [];
  List<Map<String, dynamic>> _savedAttendance = [];
  List<Map<String, dynamic>> _announcements = [];
  List<Map<String, dynamic>> _materials = [];
  String _attendanceBaseline = '[]';

  bool get _hasUnsavedAttendance =>
      _attendanceSnapshot(_attendance) != _attendanceBaseline;

  String? get _token => context.read<AuthProvider>().token;

  @override
  void onDataSync() {
    if (!_isLoading && !_isSaving && !_hasUnsavedAttendance) _load();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final token = _token;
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
      _attendanceError = null;
    });

    try {
      final classes = await PortalService.getInstructorClasses(token);
      final selectedId =
          classes.any((item) => item['id']?.toString() == _selectedClassId)
          ? _selectedClassId
          : classes.isEmpty
          ? null
          : classes.first['id']?.toString();
      final announcements = await PortalService.getInstructorAnnouncements(
        token,
      );
      var attendance = <Map<String, dynamic>>[];
      var materials = <Map<String, dynamic>>[];
      String? attendanceError;
      if (selectedId != null) {
        materials = await PortalService.getClassMaterials(token, selectedId);
        try {
          attendance = await PortalService.getAttendance(
            token,
            selectedId,
            _attendanceDate,
          );
        } catch (error) {
          attendanceError = error.toString();
        }
      }

      if (!mounted) return;
      setState(() {
        _classes = classes;
        _selectedClassId = selectedId;
        _announcements = announcements;
        _attendance = attendance;
        _savedAttendance = attendance
            .map((student) => Map<String, dynamic>.from(student))
            .toList();
        _attendanceBaseline = _attendanceSnapshot(attendance);
        _materials = materials;
        _attendanceError = attendanceError;
        _isAttendanceLoading = false;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = error.toString();
        _isAttendanceLoading = false;
      });
    }
  }

  Future<void> _loadAttendance() async {
    final token = _token;
    final classId = _selectedClassId;
    if (token == null || classId == null) return;

    setState(() {
      _isAttendanceLoading = true;
      _attendanceError = null;
      _attendance = [];
      _savedAttendance = [];
      _attendanceBaseline = _attendanceSnapshot(_attendance);
    });

    try {
      final attendance = await PortalService.getAttendance(
        token,
        classId,
        _attendanceDate,
      );
      if (!mounted) return;
      setState(() {
        _attendance = attendance;
        _savedAttendance = attendance
            .map((student) => Map<String, dynamic>.from(student))
            .toList();
        _attendanceBaseline = _attendanceSnapshot(attendance);
        _isAttendanceLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _attendanceError = error.toString();
        _isAttendanceLoading = false;
      });
    }
  }

  Future<void> _selectClass(String? id) async {
    if (id == null || id == _selectedClassId) return;
    if (!await _confirmAttendanceChanges()) {
      if (mounted) setState(() {});
      return;
    }
    setState(() {
      _selectedClassId = id;
      _isLoading = true;
      _errorMessage = null;
    });
    await _load();
  }

  Future<void> _shareMaterialWithClass(String? classId) async {
    if (classId == null) return;
    if (classId != _selectedClassId) {
      if (!await _confirmAttendanceChanges()) {
        if (mounted) setState(() {});
        return;
      }
      setState(() {
        _selectedClassId = classId;
        _isLoading = true;
        _errorMessage = null;
      });
      await _load();
      if (!mounted || _errorMessage != null) return;
      setState(() => _tab = 4);
    } else if (_tab != 4) {
      setState(() => _tab = 4);
    }
    if (mounted) await _addMaterial();
  }

  Future<void> _selectAttendanceDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _attendanceDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null) return;
    if (!await _confirmAttendanceChanges()) return;
    setState(() => _attendanceDate = date);
    await _loadAttendance();
  }

  Future<void> _saveAttendance() async {
    final token = _token;
    final classId = _selectedClassId;
    if (token == null || classId == null) return;
    if (_attendance.any(
      (student) => (student['status']?.toString() ?? '').isEmpty,
    )) {
      _showMessage('Choose an attendance status for every student.');
      return;
    }

    setState(() => _isSaving = true);
    try {
      await PortalService.saveAttendance(
        token,
        classId,
        _attendanceDate,
        _attendance
            .map(
              (student) => {
                'studentId': student['studentId'],
                'status': student['status'],
                'notes': student['notes'],
              },
            )
            .toList(),
      );
      if (mounted) {
        setState(() {
          _savedAttendance = _attendance
              .map((student) => Map<String, dynamic>.from(student))
              .toList();
          _attendanceBaseline = _attendanceSnapshot(_savedAttendance);
        });
      }
      _showMessage('Attendance saved.');
    } catch (error) {
      _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  String _attendanceSnapshot(List<Map<String, dynamic>> students) => jsonEncode(
    students
        .map(
          (student) => {
            'studentId': student['studentId'],
            'status': student['status'],
            'notes': student['notes'],
          },
        )
        .toList(),
  );

  Future<bool> _confirmAttendanceChanges() async {
    if (!_hasUnsavedAttendance) return true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard attendance changes?'),
        content: const Text(
          'You have unsaved attendance updates. Leave without saving them?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard != true) return false;
    if (!mounted) return false;
    setState(() {
      _attendance = _savedAttendance
          .map((student) => Map<String, dynamic>.from(student))
          .toList();
      _attendanceBaseline = _attendanceSnapshot(_savedAttendance);
    });
    return true;
  }

  Future<void> _markAllPresent() async {
    if (_attendance.isEmpty || _isSaving) return;
    setState(() {
      for (final student in _attendance) {
        student['status'] = 'Present';
      }
    });
  }

  Future<void> _selectTab(int index) async {
    if (index == _tab || !await _confirmAttendanceChanges()) return;
    if (mounted) setState(() => _tab = index);
  }

  Future<void> _showReport() async {
    final classId = _selectedClassId;
    final token = _token;
    if (classId == null || token == null) return;
    final from = await showDatePicker(
      context: context,
      initialDate: _attendanceDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      helpText: 'Report start date',
    );
    if (from == null || !mounted) return;
    final to = await showDatePicker(
      context: context,
      initialDate: from,
      firstDate: from,
      lastDate: DateTime.now().add(const Duration(days: 365)),
      helpText: 'Report end date',
    );
    if (to == null || !mounted) return;

    try {
      final report = await PortalService.getAttendanceReport(
        token,
        classId,
        from,
        to,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Attendance report'),
          content: SizedBox(
            width: double.maxFinite,
            child: report.isEmpty
                ? const Text('No attendance records for this period.')
                : ListView(
                    shrinkWrap: true,
                    children: report
                        .map(
                          (student) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              student['studentName']?.toString() ?? 'Student',
                            ),
                            subtitle: Text(
                              'Present ${student['present']}  •  Absent ${student['absent']}  •  Late ${student['late']}  •  Excused ${student['excused']}',
                            ),
                            trailing: Text(
                              '${(student['attendanceRate'] as num?)?.toStringAsFixed(0) ?? '0'}%',
                            ),
                          ),
                        )
                        .toList(),
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      _showMessage(error.toString());
    }
  }

  Future<void> _editAnnouncement([Map<String, dynamic>? existing]) async {
    final token = _token;
    final classId = _selectedClassId;
    if (token == null || classId == null) return;
    final titleController = TextEditingController(
      text: existing?['title']?.toString() ?? '',
    );
    final descriptionController = TextEditingController(
      text: existing?['description']?.toString() ?? '',
    );
    DateTime? eventDate = DateTime.tryParse(
      existing?['eventDate']?.toString() ?? '',
    );

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            existing == null ? 'New announcement' : 'Edit announcement',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                TextField(
                  controller: descriptionController,
                  minLines: 3,
                  maxLines: 5,
                  decoration: const InputDecoration(labelText: 'Description'),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () async {
                    final date = await showDatePicker(
                      context: context,
                      initialDate: eventDate ?? DateTime.now(),
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now().add(const Duration(days: 3650)),
                    );
                    if (date != null) setDialogState(() => eventDate = date);
                  },
                  icon: const Icon(Icons.event),
                  label: Text(
                    eventDate == null
                        ? 'Optional event date'
                        : '${eventDate!.month}/${eventDate!.day}/${eventDate!.year}',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (result != true) {
      titleController.dispose();
      descriptionController.dispose();
      return;
    }
    if (titleController.text.trim().isEmpty ||
        descriptionController.text.trim().isEmpty) {
      _showMessage('Title and description are required.');
      titleController.dispose();
      descriptionController.dispose();
      return;
    }

    try {
      await PortalService.saveAnnouncement(
        token,
        id: existing?['id']?.toString(),
        classId: existing?['sectionStudyLoadId']?.toString() ?? classId,
        title: titleController.text.trim(),
        description: descriptionController.text.trim(),
        eventDate: eventDate,
      );
      await _load();
      _showMessage('Announcement saved.');
    } catch (error) {
      _showMessage(error.toString());
    } finally {
      titleController.dispose();
      descriptionController.dispose();
    }
  }

  Future<void> _deleteAnnouncement(Map<String, dynamic> item) async {
    final confirmed = await _confirmDelete('Delete this announcement?');
    final token = _token;
    if (!confirmed || token == null) return;
    try {
      await PortalService.deleteAnnouncement(token, item['id'].toString());
      await _load();
    } catch (error) {
      _showMessage(error.toString());
    }
  }

  Future<void> _addMaterial() async {
    final token = _token;
    final classId = _selectedClassId;
    if (token == null || classId == null) return;
    final titleController = TextEditingController();
    final descriptionController = TextEditingController();
    final urlController = TextEditingController();
    PlatformFile? file;
    DateTime? dueDate;

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Share class material'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                TextField(
                  controller: descriptionController,
                  decoration: const InputDecoration(labelText: 'Description'),
                ),
                TextField(
                  controller: urlController,
                  decoration: const InputDecoration(
                    labelText: 'External URL (optional)',
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final selectedDate = await showDatePicker(
                            context: context,
                            initialDate: dueDate ?? DateTime.now(),
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now().add(
                              const Duration(days: 3650),
                            ),
                            helpText: 'Material deadline',
                          );
                          if (selectedDate != null) {
                            setDialogState(() => dueDate = selectedDate);
                          }
                        },
                        icon: const Icon(Icons.event_outlined),
                        label: Text(
                          dueDate == null
                              ? 'Add due date (optional)'
                              : 'Due ${dueDate!.month}/${dueDate!.day}/${dueDate!.year}',
                        ),
                      ),
                    ),
                    if (dueDate != null)
                      IconButton(
                        tooltip: 'Remove due date',
                        onPressed: () => setDialogState(() => dueDate = null),
                        icon: const Icon(Icons.close),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await FilePicker.pickFiles(
                      type: FileType.custom,
                      allowedExtensions: [
                        'pdf',
                        'docx',
                        'pptx',
                        'xlsx',
                        'csv',
                        'txt',
                        'png',
                        'jpg',
                        'jpeg',
                      ],
                    );
                    if (picked.isNotEmpty) {
                      setDialogState(() => file = picked.first);
                    }
                  },
                  icon: const Icon(Icons.attach_file),
                  label: Text(file?.name ?? 'Choose a file (optional)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Share'),
            ),
          ],
        ),
      ),
    );
    if (result != true) {
      titleController.dispose();
      descriptionController.dispose();
      urlController.dispose();
      return;
    }

    try {
      if (titleController.text.trim().isEmpty) {
        throw const PortalServiceException('Title is required.');
      }
      if (file == null && urlController.text.trim().isEmpty) {
        throw const PortalServiceException('Choose a file or enter a URL.');
      }
      if (file != null && urlController.text.trim().isNotEmpty) {
        throw const PortalServiceException(
          'Choose a file or enter a URL, not both.',
        );
      }
      await PortalService.addClassMaterial(
        token,
        classId: classId,
        title: titleController.text.trim(),
        description: descriptionController.text.trim(),
        dueDate: dueDate,
        file: file,
        url: file == null ? urlController.text.trim() : null,
      );
      await _load();
      _showMessage('Class material shared.');
    } catch (error) {
      _showMessage(error.toString());
    } finally {
      titleController.dispose();
      descriptionController.dispose();
      urlController.dispose();
    }
  }

  Future<void> _deleteMaterial(Map<String, dynamic> item) async {
    final confirmed = await _confirmDelete('Remove this class material?');
    final token = _token;
    if (!confirmed || token == null) return;
    try {
      await PortalService.deleteClassMaterial(token, item['id'].toString());
      await _load();
    } catch (error) {
      _showMessage(error.toString());
    }
  }

  Future<void> _openMaterial(Map<String, dynamic> item) async {
    final token = _token;
    if (token == null) return;
    final fileName = item['originalFileName']?.toString();
    try {
      if (fileName != null && fileName.isNotEmpty) {
        await PortalService.saveInstructorMaterial(
          token,
          id: item['id'].toString(),
          fileName: fileName,
        );
        _showMessage('Material saved successfully.');
        return;
      }
      final uri = Uri.tryParse(item['url']?.toString() ?? '');
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        throw const PortalServiceException(
          'This material has an invalid or insecure URL.',
        );
      }
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw const PortalServiceException('Could not open this material.');
      }
    } catch (error) {
      _showMessage(error.toString());
    }
  }

  Future<bool> _confirmDelete(String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      ) ??
      false;

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  String _dateLabel(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return '';
    return '${date.month}/${date.day}/${date.year}';
  }

  String? _attendanceStatus(Map<String, dynamic> student) =>
      switch (student['status']?.toString().trim().toLowerCase()) {
        'present' => 'Present',
        'absent' => 'Absent',
        'late' => 'Late',
        'excused' => 'Excused',
        _ => null,
      };

  int _attendanceCount(String status) => _attendance
      .where(
        (student) =>
            student['status']?.toString().trim().toLowerCase() ==
            status.toLowerCase(),
      )
      .length;

  String _studentInitials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return 'S';
    return parts.length == 1
        ? parts.first.substring(0, 1).toUpperCase()
        : '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}'
              .toUpperCase();
  }

  int _enrolledStudentCount() => _classes.fold(0, (total, item) {
    final count = item['enrolledCount'];
    return total + (count is num ? count.toInt() : int.tryParse('$count') ?? 0);
  });

  bool _isScheduledToday(Map<String, dynamic> item) {
    final rawDays = item['days']?.toString().toUpperCase() ?? '';
    final weekday = DateTime.now().weekday;
    final days = <int>{};
    final dayPattern = RegExp(
      r'\b(MONDAY|MON|TUESDAY|TUES|TUE|WEDNESDAY|WED|THURSDAY|THURS|THU|FRIDAY|FRI|SATURDAY|SAT|SUNDAY|SUN)\b',
    );
    for (final match in dayPattern.allMatches(rawDays)) {
      final token = match.group(0)!;
      days.add(switch (token) {
        'MON' || 'MONDAY' => DateTime.monday,
        'TUE' || 'TUES' || 'TUESDAY' => DateTime.tuesday,
        'WED' || 'WEDNESDAY' => DateTime.wednesday,
        'THU' || 'THURS' || 'THURSDAY' => DateTime.thursday,
        'FRI' || 'FRIDAY' => DateTime.friday,
        'SAT' || 'SATURDAY' => DateTime.saturday,
        'SUN' || 'SUNDAY' => DateTime.sunday,
        _ => 0,
      });
    }

    final compactDays = rawDays.replaceAll(RegExp(r'[^A-Z]'), '');
    if (compactDays.contains('MWF')) {
      days.addAll([DateTime.monday, DateTime.wednesday, DateTime.friday]);
    }
    if (compactDays.contains('TTH') || compactDays.contains('TR')) {
      days.addAll([DateTime.tuesday, DateTime.thursday]);
    }
    return days.contains(weekday);
  }

  Widget _buildHome() {
    final todayClasses = _classes.where(_isScheduledToday).toList()
      ..sort((a, b) {
        final aTime = a['startTime']?.toString() ?? '';
        final bTime = b['startTime']?.toString() ?? '';
        return aTime.compareTo(bTime);
      });
    final markedCount =
        _attendanceCount('Present') +
        _attendanceCount('Absent') +
        _attendanceCount('Late') +
        _attendanceCount('Excused');
    final now = DateTime.now();
    final greeting = switch (now.hour) {
      < 12 => 'Good morning',
      < 17 => 'Good afternoon',
      _ => 'Good evening',
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
      children: [
        Text(
          greeting,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
            color: AppColors.deepCerulean,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Here’s your teaching overview for today.',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: AppColors.mutedInk),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            _homeMetric('${_classes.length}', 'Classes'),
            const SizedBox(width: 8),
            _homeMetric('${_enrolledStudentCount()}', 'Students'),
            const SizedBox(width: 8),
            _homeMetric(
              _attendance.isEmpty ? '—' : '$markedCount/${_attendance.length}',
              'Attendance',
            ),
          ],
        ),
        const SizedBox(height: 22),
        _sectionHeading(
          'Quick actions',
          'Jump straight to the tasks you use most.',
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _quickAction(
              icon: Icons.fact_check_outlined,
              label: 'Attendance',
              onTap: () => _selectTab(2),
            ),
            _quickAction(
              icon: Icons.campaign_outlined,
              label: 'Class updates',
              onTap: () => _selectTab(3),
            ),
            _quickAction(
              icon: Icons.folder_outlined,
              label: 'Materials',
              onTap: () => _selectTab(4),
            ),
            _quickAction(
              icon: Icons.support_agent_outlined,
              label: 'Issue reports',
              onTap: () => _selectTab(5),
            ),
          ],
        ),
        const SizedBox(height: 24),
        _sectionHeading(
          'Today’s classes',
          '${DateTime.now().month}/${DateTime.now().day} · Tap a class to select it.',
        ),
        const SizedBox(height: 10),
        if (todayClasses.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  const Icon(
                    Icons.event_available_outlined,
                    color: _brandColor,
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'No classes are listed for today. Check your assigned-class schedule.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          ...todayClasses.map(
            (item) => Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                leading: const CircleAvatar(
                  backgroundColor: AppColors.paleCerulean,
                  foregroundColor: _brandColor,
                  child: Icon(Icons.menu_book_rounded),
                ),
                title: Text(
                  '${item['subjectCode'] ?? ''} · ${item['subjectTitle'] ?? ''}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${item['sectionCode'] ?? 'Class'} · ${item['startTime'] ?? 'Time TBD'}–${item['endTime'] ?? 'Time TBD'} · ${item['room'] ?? 'Room TBD'}',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _selectClass(item['id']?.toString()),
              ),
            ),
          ),
        const SizedBox(height: 14),
        _sectionHeading(
          'All assigned sections',
          'Share learning materials with any section, any time.',
        ),
        const SizedBox(height: 10),
        ..._classes.map(
          (item) => Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: AppColors.paleCerulean,
                    foregroundColor: _brandColor,
                    child: Icon(Icons.groups_2_outlined),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${item['subjectCode'] ?? ''} · ${item['subjectTitle'] ?? ''}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Section ${item['sectionCode'] ?? '—'} · ${item['days'] ?? 'Schedule TBD'} · ${item['enrolledCount'] ?? 0} students',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: AppColors.mutedInk),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    onPressed: _isLoading
                        ? null
                        : () => _shareMaterialWithClass(item['id']?.toString()),
                    tooltip:
                        'Share material with ${item['sectionCode'] ?? 'class'}',
                    icon: const Icon(Icons.upload_file_rounded),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        _sectionHeading('Latest class updates', 'Recent announcements.'),
        const SizedBox(height: 10),
        if (_announcements.isEmpty)
          _emptyTab(
            Icons.campaign_outlined,
            'No announcements yet',
            'Class updates will appear here.',
          )
        else
          ..._announcements
              .take(2)
              .map(
                (item) => Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: AppColors.paleCerulean,
                      foregroundColor: _brandColor,
                      child: Icon(Icons.campaign_outlined),
                    ),
                    title: Text(
                      item['title']?.toString() ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      item['description']?.toString() ?? '',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => _selectTab(3),
                  ),
                ),
              ),
      ],
    );
  }

  Widget _homeMetric(String value, String label) => Expanded(
    child: Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
        child: Column(
          children: [
            Text(
              value,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: _brandColor,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: AppColors.mutedInk),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _quickAction({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) => OutlinedButton.icon(
    onPressed: onTap,
    icon: Icon(icon, size: 18),
    label: Text(label),
  );

  Future<void> _onPopInvoked(bool didPop) async {
    if (didPop || !_hasUnsavedAttendance) return;
    if (!await _confirmAttendanceChanges() || !mounted) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _refresh() async {
    if (!await _confirmAttendanceChanges()) return;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme: Theme.of(
          context,
        ).colorScheme.copyWith(primary: _brandColor),
        scaffoldBackgroundColor: _pageColor,
        cardTheme: CardThemeData(
          color: AppColors.surface,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: AppColors.outline),
          ),
        ),
      ),
      child: PopScope<void>(
        canPop: !_hasUnsavedAttendance || _allowPop,
        onPopInvokedWithResult: (didPop, _) => _onPopInvoked(didPop),
        child: Scaffold(
          backgroundColor: _pageColor,
          appBar: AppBar(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            titleSpacing: 20,
            title: const Text('Instructor Portal'),
            actions: [
              IconButton.filledTonal(
                onPressed: _isLoading ? null : _refresh,
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh_rounded),
              ),
              IconButton(
                onPressed: () async {
                  final authProvider = context.read<AuthProvider>();
                  if (!await _confirmAttendanceChanges()) return;
                  await authProvider.logout();
                },
                tooltip: 'Sign out',
                icon: const Icon(Icons.logout_rounded),
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: _tab == 5
              ? _buildTab()
              : _isLoading
              ? const Center(child: CircularProgressIndicator())
              : _errorMessage != null
              ? _buildError()
              : _classes.isEmpty
              ? _buildEmptyClasses()
              : Column(
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1120),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                              child: Row(
                                children: [
                                  Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      color: AppColors.paleCerulean,
                                      borderRadius: BorderRadius.circular(13),
                                    ),
                                    child: const Icon(
                                      Icons.menu_book_rounded,
                                      color: _brandColor,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: DropdownButtonFormField<String>(
                                      initialValue: _selectedClassId,
                                      decoration: const InputDecoration(
                                        labelText: 'Assigned class',
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        filled: false,
                                        contentPadding: EdgeInsets.symmetric(
                                          vertical: 8,
                                        ),
                                      ),
                                      items: _classes
                                          .map(
                                            (item) => DropdownMenuItem(
                                              value: item['id'].toString(),
                                              child: Text(
                                                '${item['subjectCode']} · ${item['sectionCode']}',
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          )
                                          .toList(),
                                      onChanged: _selectClass,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1120),
                          child: _buildTab(),
                        ),
                      ),
                    ),
                  ],
                ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: _selectTab,
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: 'Home',
              ),
              NavigationDestination(
                icon: Icon(Icons.class_outlined),
                selectedIcon: Icon(Icons.class_rounded),
                label: 'Classes',
              ),
              NavigationDestination(
                icon: Icon(Icons.fact_check_outlined),
                selectedIcon: Icon(Icons.fact_check_rounded),
                label: 'Attendance',
              ),
              NavigationDestination(
                icon: Icon(Icons.campaign_outlined),
                selectedIcon: Icon(Icons.campaign_rounded),
                label: 'Updates',
              ),
              NavigationDestination(
                icon: Icon(Icons.folder_outlined),
                selectedIcon: Icon(Icons.folder_rounded),
                label: 'Materials',
              ),
              NavigationDestination(
                icon: Icon(Icons.support_agent_outlined),
                selectedIcon: Icon(Icons.support_agent_rounded),
                label: 'Issues',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTab() {
    return switch (_tab) {
      0 => _buildHome(),
      1 => _buildClasses(),
      2 => _buildAttendance(),
      3 => _buildAnnouncements(),
      4 => _buildMaterials(),
      _ => const InstructorIssueReportsScreen(),
    };
  }

  Widget _buildClasses() => ListView(
    padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
    children: [
      _sectionHeading('Your classes', 'Select a class to manage its records.'),
      const SizedBox(height: 12),
      ..._classes.map((item) {
        final selected = item['id']?.toString() == _selectedClassId;
        return Card(
          color: selected ? AppColors.paleCerulean : Colors.white,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 10,
            ),
            leading: CircleAvatar(
              backgroundColor: AppColors.paleCerulean,
              foregroundColor: _brandColor,
              child: const Icon(Icons.menu_book_rounded),
            ),
            title: Text(
              '${item['subjectCode']} · ${item['subjectTitle']}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${item['programCode']} · Year ${item['yearLevel']} · Section ${item['sectionCode']}\n'
                '${item['days']} ${item['startTime']}-${item['endTime']} · ${item['room'] ?? 'Room TBD'}\n'
                '${item['enrolledCount']} students',
              ),
            ),
            isThreeLine: true,
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _selectClass(item['id']?.toString()),
          ),
        );
      }),
    ],
  );

  Widget _buildAttendance() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionHeading(
                'Attendance',
                'Mark attendance and add notes for your students.',
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        backgroundColor: Colors.white,
                        side: const BorderSide(color: Color(0xFFE5E1EC)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _selectAttendanceDate,
                      icon: const Icon(Icons.calendar_month_rounded),
                      label: Text(
                        '${_attendanceDate.month}/${_attendanceDate.day}/${_attendanceDate.year}',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  IconButton.filledTonal(
                    onPressed: _showReport,
                    tooltip: 'Attendance report',
                    icon: const Icon(Icons.bar_chart_rounded),
                  ),
                ],
              ),
              if (_attendance.isNotEmpty) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    _attendanceSummary(
                      'Present',
                      _attendanceCount('Present'),
                      const Color(0xFF21875A),
                      Icons.check_circle_outline_rounded,
                    ),
                    const SizedBox(width: 8),
                    _attendanceSummary(
                      'Absent',
                      _attendanceCount('Absent'),
                      const Color(0xFFC44D52),
                      Icons.cancel_outlined,
                    ),
                    const SizedBox(width: 8),
                    _attendanceSummary(
                      'Unmarked',
                      _attendance.length -
                          _attendanceCount('Present') -
                          _attendanceCount('Absent') -
                          _attendanceCount('Late') -
                          _attendanceCount('Excused'),
                      const Color(0xFF777382),
                      Icons.more_horiz_rounded,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: _isSaving ? null : _markAllPresent,
                      icon: const Icon(Icons.done_all_rounded),
                      label: const Text('Mark all present'),
                    ),
                    const Spacer(),
                    if (_hasUnsavedAttendance)
                      const Chip(
                        avatar: Icon(
                          Icons.edit_outlined,
                          size: 16,
                          color: Color(0xFF9A5A00),
                        ),
                        label: Text('Unsaved'),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: _isAttendanceLoading
              ? const Center(child: CircularProgressIndicator())
              : _attendanceError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.event_busy_outlined,
                          size: 44,
                          color: Color(0xFFB36B14),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Attendance isn’t available for this date.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _attendanceError!,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _selectAttendanceDate,
                          icon: const Icon(Icons.calendar_month_rounded),
                          label: const Text('Choose another date'),
                        ),
                        TextButton(
                          onPressed: _loadAttendance,
                          child: const Text('Retry this date'),
                        ),
                      ],
                    ),
                  ),
                )
              : _attendance.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.groups_2_outlined,
                          size: 48,
                          color: Color(0xFF9692A0),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No students enrolled',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Students enrolled in this class will appear here.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
                  itemCount: _attendance.length,
                  itemBuilder: (context, index) {
                    final student = _attendance[index];
                    final name =
                        student['studentName']?.toString() ?? 'Student';
                    final status = _attendanceStatus(student);
                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 22,
                                  backgroundColor: AppColors.paleCerulean,
                                  foregroundColor: _brandColor,
                                  child: Text(
                                    _studentInitials(name),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        name,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                      if ((student['email']
                                              ?.toString()
                                              .isNotEmpty ??
                                          false))
                                        Text(
                                          student['email'].toString(),
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.copyWith(
                                                color: const Color(0xFF777382),
                                              ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (status != null) _statusBadge(status),
                              ],
                            ),
                            const SizedBox(height: 16),
                            DropdownButtonFormField<String>(
                              initialValue: status,
                              decoration: const InputDecoration(
                                labelText: 'Status',
                                isDense: true,
                                prefixIcon: Icon(Icons.fact_check_outlined),
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: 'Present',
                                  child: Text('Present'),
                                ),
                                DropdownMenuItem(
                                  value: 'Absent',
                                  child: Text('Absent'),
                                ),
                                DropdownMenuItem(
                                  value: 'Late',
                                  child: Text('Late'),
                                ),
                                DropdownMenuItem(
                                  value: 'Excused',
                                  child: Text('Excused'),
                                ),
                              ],
                              onChanged: (value) => setState(
                                () => student['status'] = value ?? '',
                              ),
                            ),
                            TextFormField(
                              initialValue: student['notes']?.toString() ?? '',
                              decoration: const InputDecoration(
                                labelText: 'Notes (optional)',
                                prefixIcon: Icon(Icons.notes_rounded),
                              ),
                              onChanged: (value) =>
                                  setState(() => student['notes'] = value),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: _brandColor,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _isSaving || !_hasUnsavedAttendance
                        ? null
                        : _saveAttendance,
                    icon: const Icon(Icons.save_outlined),
                    label: Text(
                      _isSaving
                          ? 'Saving attendance...'
                          : _hasUnsavedAttendance
                          ? 'Save attendance'
                          : 'Attendance saved',
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAnnouncements() => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
        child: Row(
          children: [
            Expanded(
              child: _sectionHeading(
                'Class updates',
                'Keep your students informed.',
              ),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: _brandColor,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              onPressed: _editAnnouncement,
              icon: const Icon(Icons.add_rounded),
              label: const Text('New'),
            ),
          ],
        ),
      ),
      Expanded(
        child: _announcements.isEmpty
            ? _emptyTab(
                Icons.campaign_outlined,
                'No announcements yet',
                'Create an update to share it with your class.',
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
                itemCount: _announcements.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final item = _announcements[index];
                  return Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
                      leading: CircleAvatar(
                        backgroundColor: AppColors.paleCerulean,
                        foregroundColor: _brandColor,
                        child: const Icon(Icons.campaign_outlined),
                      ),
                      title: Text(
                        item['title']?.toString() ?? '',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text(
                          '${item['subjectCode'] ?? ''} · ${item['sectionCode'] ?? ''}\n'
                          '${item['description'] ?? ''}',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      isThreeLine: true,
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) => value == 'edit'
                            ? _editAnnouncement(item)
                            : _deleteAnnouncement(item),
                        itemBuilder: (context) => const [
                          PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    ],
  );

  Widget _buildMaterials() => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
        child: Row(
          children: [
            Expanded(
              child: _sectionHeading(
                'Class materials',
                'Share useful resources with your students.',
              ),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: _brandColor,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              onPressed: _addMaterial,
              icon: const Icon(Icons.upload_file_rounded),
              label: const Text('Share'),
            ),
          ],
        ),
      ),
      Expanded(
        child: _materials.isEmpty
            ? _emptyTab(
                Icons.folder_open_outlined,
                'No materials yet',
                'Share a file or link with this class.',
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
                itemCount: _materials.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final item = _materials[index];
                  return Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
                      leading: CircleAvatar(
                        backgroundColor: AppColors.paleCerulean,
                        foregroundColor: AppColors.deepCerulean,
                        child: Icon(
                          item['originalFileName'] != null
                              ? Icons.description_outlined
                              : Icons.link_rounded,
                        ),
                      ),
                      title: Text(
                        item['title']?.toString() ?? '',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        [
                          if (item['dueDate'] != null &&
                              DateTime.tryParse(item['dueDate'].toString()) !=
                                  null)
                            'Due ${_dateLabel(item['dueDate'])}',
                          item['originalFileName']?.toString() ??
                              item['url']?.toString() ??
                              item['description']?.toString() ??
                              '',
                        ].where((value) => value.isNotEmpty).join('\n'),
                      ),
                      trailing: IconButton(
                        tooltip: 'Remove material',
                        onPressed: () => _deleteMaterial(item),
                        icon: const Icon(Icons.delete_outline),
                      ),
                      onTap: () => _openMaterial(item),
                    ),
                  );
                },
              ),
      ),
    ],
  );

  Widget _buildEmptyClasses() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.school_outlined, size: 52, color: Color(0xFF9692A0)),
          const SizedBox(height: 12),
          const Text(
            'No classes assigned yet',
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
          ),
          const SizedBox(height: 6),
          const Text(
            'Classes assigned to your instructor account will appear here.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Refresh'),
          ),
        ],
      ),
    ),
  );

  Widget _sectionHeading(String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: Theme.of(
          context,
        ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 3),
      Text(
        subtitle,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: const Color(0xFF777382)),
      ),
    ],
  );

  Widget _attendanceSummary(
    String label,
    int count,
    Color color,
    IconData icon,
  ) => Expanded(
    child: Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                '$count $label',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _statusBadge(String status) {
    final color = switch (status) {
      'Present' => const Color(0xFF21875A),
      'Absent' => const Color(0xFFC44D52),
      'Late' => const Color(0xFFB36B14),
      _ => const Color(0xFF5571A5),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _emptyTab(IconData icon, String title, String subtitle) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 46, color: const Color(0xFF9692A0)),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
          ),
          const SizedBox(height: 4),
          Text(subtitle, textAlign: TextAlign.center),
        ],
      ),
    ),
  );

  Widget _buildError() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, color: Colors.red, size: 42),
          const SizedBox(height: 12),
          Text(_errorMessage!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _load, child: const Text('Retry')),
        ],
      ),
    ),
  );
}
