import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/auth_provider.dart';
import '../../services/portal_service.dart';

class InstructorDashboardScreen extends StatefulWidget {
  const InstructorDashboardScreen({super.key});

  @override
  State<InstructorDashboardScreen> createState() =>
      _InstructorDashboardScreenState();
}

class _InstructorDashboardScreenState extends State<InstructorDashboardScreen> {
  int _tab = 0;
  bool _isLoading = true;
  bool _isSaving = false;
  String? _errorMessage;
  String? _selectedClassId;
  DateTime _attendanceDate = DateTime.now();
  List<Map<String, dynamic>> _classes = [];
  List<Map<String, dynamic>> _attendance = [];
  List<Map<String, dynamic>> _announcements = [];
  List<Map<String, dynamic>> _materials = [];

  String? get _token => context.read<AuthProvider>().token;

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
      if (selectedId != null) {
        final results = await Future.wait([
          PortalService.getAttendance(token, selectedId, _attendanceDate),
          PortalService.getClassMaterials(token, selectedId),
        ]);
        attendance = results[0];
        materials = results[1];
      }

      if (!mounted) return;
      setState(() {
        _classes = classes;
        _selectedClassId = selectedId;
        _announcements = announcements;
        _attendance = attendance;
        _materials = materials;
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

  Future<void> _selectClass(String? id) async {
    if (id == null || id == _selectedClassId) return;
    setState(() {
      _selectedClassId = id;
      _isLoading = true;
      _errorMessage = null;
    });
    await _load();
  }

  Future<void> _selectAttendanceDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _attendanceDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null) return;
    setState(() {
      _attendanceDate = date;
      _isLoading = true;
    });
    await _load();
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
      _showMessage('Attendance saved.');
    } catch (error) {
      _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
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
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await FilePicker.pickFiles(
                      withData: true,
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
                    if (picked != null && picked.files.isNotEmpty) {
                      setDialogState(() => file = picked.files.single);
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Instructor Portal'),
        actions: [
          IconButton(
            onPressed: _isLoading ? null : _load,
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            onPressed: () async {
              await context.read<AuthProvider>().logout();
            },
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
          ? _buildError()
          : _classes.isEmpty
          ? _buildEmptyClasses()
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: DropdownButtonFormField<String>(
                    value: _selectedClassId,
                    decoration: const InputDecoration(
                      labelText: 'Assigned class',
                      border: OutlineInputBorder(),
                    ),
                    items: _classes
                        .map(
                          (item) => DropdownMenuItem(
                            value: item['id'].toString(),
                            child: Text(
                              '${item['subjectCode']} • ${item['sectionCode']}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: _selectClass,
                  ),
                ),
                Expanded(child: _buildTab()),
              ],
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) => setState(() => _tab = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.class_outlined),
            label: 'Classes',
          ),
          NavigationDestination(
            icon: Icon(Icons.fact_check_outlined),
            label: 'Attendance',
          ),
          NavigationDestination(
            icon: Icon(Icons.campaign_outlined),
            label: 'Updates',
          ),
          NavigationDestination(
            icon: Icon(Icons.folder_outlined),
            label: 'Materials',
          ),
        ],
      ),
    );
  }

  Widget _buildTab() {
    return switch (_tab) {
      0 => _buildClasses(),
      1 => _buildAttendance(),
      2 => _buildAnnouncements(),
      _ => _buildMaterials(),
    };
  }

  Widget _buildClasses() => ListView(
    padding: const EdgeInsets.all(16),
    children: _classes.map((item) {
      final selected = item['id']?.toString() == _selectedClassId;
      return Card(
        color: selected ? Theme.of(context).colorScheme.primaryContainer : null,
        child: ListTile(
          leading: const Icon(Icons.school_outlined),
          title: Text('${item['subjectCode']} - ${item['subjectTitle']}'),
          subtitle: Text(
            '${item['programCode']} • Year ${item['yearLevel']} • ${item['sectionCode']}\n'
            '${item['days']} ${item['startTime']}-${item['endTime']} • ${item['room'] ?? 'Room TBD'}\n'
            '${item['enrolledCount']} students',
          ),
          isThreeLine: true,
          onTap: () => _selectClass(item['id']?.toString()),
        ),
      );
    }).toList(),
  );

  Widget _buildAttendance() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _selectAttendanceDate,
                  icon: const Icon(Icons.calendar_today),
                  label: Text(
                    '${_attendanceDate.month}/${_attendanceDate.day}/${_attendanceDate.year}',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: _showReport,
                tooltip: 'Attendance report',
                icon: const Icon(Icons.analytics_outlined),
              ),
            ],
          ),
        ),
        Expanded(
          child: _attendance.isEmpty
              ? const Center(child: Text('No students enrolled in this class.'))
              : ListView.builder(
                  itemCount: _attendance.length,
                  itemBuilder: (context, index) {
                    final student = _attendance[index];
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              student['studentName']?.toString() ?? 'Student',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            Text(student['email']?.toString() ?? ''),
                            const SizedBox(height: 8),
                            DropdownButtonFormField<String>(
                              value:
                                  (student['status']?.toString().isEmpty ??
                                      true)
                                  ? null
                                  : student['status'].toString(),
                              decoration: const InputDecoration(
                                labelText: 'Status',
                                border: OutlineInputBorder(),
                                isDense: true,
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
                              ),
                              onChanged: (value) => student['notes'] = value,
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
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _isSaving ? null : _saveAttendance,
                icon: const Icon(Icons.save_outlined),
                label: Text(_isSaving ? 'Saving...' : 'Save attendance'),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAnnouncements() => Column(
    children: [
      Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            onPressed: _editAnnouncement,
            icon: const Icon(Icons.add),
            label: const Text('New'),
          ),
        ),
      ),
      Expanded(
        child: _announcements.isEmpty
            ? const Center(child: Text('No announcements yet.'))
            : ListView.builder(
                itemCount: _announcements.length,
                itemBuilder: (context, index) {
                  final item = _announcements[index];
                  return Card(
                    margin: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: ListTile(
                      title: Text(item['title']?.toString() ?? ''),
                      subtitle: Text(
                        '${item['subjectCode'] ?? ''} • ${item['sectionCode'] ?? ''}\n'
                        '${item['description'] ?? ''}',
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
      Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            onPressed: _addMaterial,
            icon: const Icon(Icons.upload_file),
            label: const Text('Share material'),
          ),
        ),
      ),
      Expanded(
        child: _materials.isEmpty
            ? const Center(child: Text('No materials shared for this class.'))
            : ListView.builder(
                itemCount: _materials.length,
                itemBuilder: (context, index) {
                  final item = _materials[index];
                  return Card(
                    margin: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: ListTile(
                      leading: const Icon(Icons.description_outlined),
                      title: Text(item['title']?.toString() ?? ''),
                      subtitle: Text(
                        item['originalFileName']?.toString() ??
                            item['url']?.toString() ??
                            item['description']?.toString() ??
                            '',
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
          const Icon(Icons.school_outlined, size: 52),
          const SizedBox(height: 12),
          const Text(
            'No classes are assigned to your instructor account yet.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _load, child: const Text('Refresh')),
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
