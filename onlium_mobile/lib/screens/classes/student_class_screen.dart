import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/auth_provider.dart';
import '../../services/data_sync_service.dart';
import '../../services/portal_service.dart';

enum StudentClassContent { announcements, materials, calendar }

class StudentClassScreen extends StatefulWidget {
  final bool showAppBar;
  final StudentClassContent? content;
  final bool isActive;

  const StudentClassScreen({
    super.key,
    this.showAppBar = true,
    this.content,
    this.isActive = true,
  });

  @override
  State<StudentClassScreen> createState() => _StudentClassScreenState();
}

class _StudentClassScreenState extends State<StudentClassScreen>
    with DataSyncAware<StudentClassScreen> {
  static const _monthNames = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  bool _isLoading = true;
  String? _errorMessage;
  int _displayedYear = DateTime.now().year;
  int _displayedMonthNumber = DateTime.now().month;
  DateTime _selectedDate = DateTime.now();
  List<Map<String, dynamic>> _announcements = [];
  List<Map<String, dynamic>> _materials = [];
  List<Map<String, dynamic>> _calendarEvents = [];

  @override
  bool get isDataSyncActive => widget.isActive;

  @override
  void onDataSync() {
    if (!_isLoading) _load();
  }

  @override
  void initState() {
    super.initState();
    if (widget.isActive) _load();
  }

  @override
  void didUpdateWidget(covariant StudentClassScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _load();
    }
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
      final content = widget.content;
      final results = content == null
          ? await Future.wait([
              PortalService.getStudentAnnouncements(token),
              PortalService.getStudentMaterials(token),
              PortalService.getSchoolCalendarEvents(token),
            ])
          : await Future.wait([
              if (content == StudentClassContent.announcements)
                PortalService.getStudentAnnouncements(token),
              if (content == StudentClassContent.materials)
                PortalService.getStudentMaterials(token),
              if (content == StudentClassContent.calendar)
                PortalService.getSchoolCalendarEvents(token),
            ]);
      if (!mounted) return;
      final announcements = content == null
          ? results[0]
          : content == StudentClassContent.announcements
          ? results[0]
          : <Map<String, dynamic>>[];
      final materials = content == null
          ? results[1]
          : content == StudentClassContent.materials
          ? results[0]
          : <Map<String, dynamic>>[];
      final events =
          (content == null
                ? results[2]
                : content == StudentClassContent.calendar
                ? results[0]
                : <Map<String, dynamic>>[])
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
        _announcements = announcements;
        _materials = materials;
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
      if (!opened) {
        throw const PortalServiceException('Could not open this material.');
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.showAppBar) {
      return Scaffold(
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null
            ? _ErrorState(message: _errorMessage!, onRetry: _load)
            : switch (widget.content) {
                StudentClassContent.announcements => _buildAnnouncements(),
                StudentClassContent.materials => _buildMaterials(),
                StudentClassContent.calendar => _buildCalendar(),
                null => _buildAnnouncements(),
              },
      );
    }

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
        separatorBuilder: (_, _) => const SizedBox(height: 10),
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
                    _subjectLabel(item),
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  if (_instructorName(item).isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Posted by ${_instructorName(item)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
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

    final today = DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    final datedMaterials =
        _materials
            .where((material) => _materialDueDate(material) != null)
            .toList()
          ..sort((first, second) {
            final firstDate = _materialDueDate(first)!;
            final secondDate = _materialDueDate(second)!;
            final firstOverdue = firstDate.isBefore(todayDate);
            final secondOverdue = secondDate.isBefore(todayDate);
            if (firstOverdue != secondOverdue) {
              return firstOverdue ? -1 : 1;
            }
            return firstDate.compareTo(secondDate);
          });
    final materialsBySubject = <String, List<Map<String, dynamic>>>{};
    for (final material in _materials) {
      final subjectCode = material['subjectCode']?.toString().trim() ?? '';
      final subjectTitle = material['subjectTitle']?.toString().trim() ?? '';
      final subjectKey = subjectCode.isNotEmpty
          ? subjectCode
          : subjectTitle.isNotEmpty
          ? subjectTitle
          : 'Other materials';
      materialsBySubject.putIfAbsent(subjectKey, () => []).add(material);
    }

    final subjectKeys = materialsBySubject.keys.toList()..sort();
    for (final materials in materialsBySubject.values) {
      materials.sort((first, second) {
        final firstDueDate = _materialDueDate(first);
        final secondDueDate = _materialDueDate(second);
        if (firstDueDate != null && secondDueDate != null) {
          return firstDueDate.compareTo(secondDueDate);
        }
        if (firstDueDate != null) return -1;
        if (secondDueDate != null) return 1;
        return (second['createdAt']?.toString() ?? '').compareTo(
          first['createdAt']?.toString() ?? '',
        );
      });
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (datedMaterials.isNotEmpty) ...[
            Text(
              'Deadlines',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            ...datedMaterials.map(
              (material) => _buildDeadlineCard(material, todayDate),
            ),
            const SizedBox(height: 16),
          ],
          Text(
            'Materials by subject',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          ...subjectKeys.map((subjectKey) {
            final materials = materialsBySubject[subjectKey]!;
            final subjectTitle =
                materials.first['subjectTitle']?.toString().trim() ?? '';
            final sectionCodes =
                materials
                    .map(
                      (material) => material['sectionCode']?.toString().trim(),
                    )
                    .whereType<String>()
                    .where((section) => section.isNotEmpty)
                    .toSet()
                    .toList()
                  ..sort();
            final heading = subjectTitle.isEmpty || subjectTitle == subjectKey
                ? subjectKey
                : '$subjectKey · $subjectTitle';

            return Card(
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                leading: const Icon(Icons.menu_book_outlined),
                title: Text(heading),
                subtitle: Text(
                  [
                    if (sectionCodes.isNotEmpty)
                      'Section ${sectionCodes.join(', ')}',
                    '${materials.length} ${materials.length == 1 ? 'material' : 'materials'}',
                  ].join(' • '),
                ),
                children: materials.map(_buildMaterialTile).toList(),
              ),
            );
          }),
        ],
      ),
    );
  }

  DateTime? _materialDueDate(Map<String, dynamic> material) {
    final parsed = DateTime.tryParse(material['dueDate']?.toString() ?? '');
    if (parsed == null) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  String _subjectLabel(Map<String, dynamic> item) {
    final subjectCode = item['subjectCode']?.toString().trim() ?? '';
    final subjectTitle = item['subjectTitle']?.toString().trim() ?? '';
    final sectionCode = item['sectionCode']?.toString().trim() ?? '';
    final subject = [
      if (subjectCode.isNotEmpty) subjectCode,
      if (subjectTitle.isNotEmpty && subjectTitle != subjectCode) subjectTitle,
    ].join(' · ');
    return [
      if (subject.isNotEmpty) subject,
      if (sectionCode.isNotEmpty) 'Section $sectionCode',
    ].join(' • ');
  }

  String _instructorName(Map<String, dynamic> item) =>
      item['instructorName']?.toString().trim() ?? '';

  Widget _buildDeadlineCard(Map<String, dynamic> material, DateTime today) {
    final dueDate = _materialDueDate(material)!;
    final daysRemaining = dueDate.difference(today).inDays;
    final isOverdue = daysRemaining < 0;
    final status = isOverdue
        ? 'Overdue'
        : daysRemaining == 0
        ? 'Due today'
        : daysRemaining == 1
        ? 'Due tomorrow'
        : 'Due in $daysRemaining days';
    final color = isOverdue ? Colors.red : Colors.deepOrange;
    final subject = _subjectLabel(material);
    final instructorName = _instructorName(material);

    return Card(
      color: color.withValues(alpha: 0.06),
      child: ListTile(
        leading: Icon(
          isOverdue ? Icons.warning_amber_rounded : Icons.schedule_outlined,
          color: color,
        ),
        title: Text(material['title']?.toString() ?? 'Class material'),
        subtitle: Text(
          [
            '$status · ${_dateLabel(dueDate.toIso8601String())}',
            if (subject.isNotEmpty) subject,
            if (instructorName.isNotEmpty) 'Posted by $instructorName',
          ].join('\n'),
        ),
        isThreeLine: subject.isNotEmpty || instructorName.isNotEmpty,
        onTap: () => _openMaterial(material),
      ),
    );
  }

  Widget _buildMaterialTile(Map<String, dynamic> item) {
    final fileName = item['originalFileName']?.toString();
    final isFile = fileName != null && fileName.isNotEmpty;
    final dueDate = _materialDueDate(item);
    final subject = _subjectLabel(item);
    final instructorName = _instructorName(item);
    return ListTile(
      leading: Icon(isFile ? Icons.description_outlined : Icons.link),
      title: Text(item['title']?.toString() ?? 'Class material'),
      subtitle: Text(
        [
          if (subject.isNotEmpty) subject,
          if (instructorName.isNotEmpty) 'Posted by $instructorName',
          if (dueDate != null) 'Due ${_dateLabel(dueDate.toIso8601String())}',
          if (item['description'] != null &&
              item['description'].toString().isNotEmpty)
            item['description'].toString(),
          if (isFile) fileName,
        ].join('\n'),
      ),
      isThreeLine:
          (subject.isNotEmpty ? 1 : 0) +
              (instructorName.isNotEmpty ? 1 : 0) +
              (dueDate != null ? 1 : 0) +
              (item['description'] != null ? 1 : 0) +
              (isFile ? 1 : 0) >
          1,
      trailing: const Icon(Icons.open_in_new),
      onTap: () => _openMaterial(item),
    );
  }

  Widget _buildCalendar() {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Previous month',
                        onPressed: () => _changeDisplayedMonth(-1),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Expanded(
                        child: Text(
                          '${_monthNames[_displayedMonthNumber - 1]} $_displayedYear',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Next month',
                        onPressed: () => _changeDisplayedMonth(1),
                        icon: const Icon(Icons.chevron_right),
                      ),
                      TextButton(
                        onPressed: () {
                          final today = DateTime.now();
                          setState(() {
                            _displayedYear = today.year;
                            _displayedMonthNumber = today.month;
                            _selectedDate = today;
                          });
                        },
                        child: const Text('Today'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']
                        .map(
                          (day) => Expanded(
                            child: Center(
                              child: Text(
                                day,
                                style: TextStyle(
                                  color: Colors.blueGrey,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 8),
                  _buildCalendarGrid(),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Events for ${_dateLabel(_selectedDate.toIso8601String())}',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          ..._eventsForDate(_selectedDate).map(_buildCalendarEventCard),
          if (_eventsForDate(_selectedDate).isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(
                      Icons.event_available_outlined,
                      color: Colors.blueGrey,
                    ),
                    SizedBox(width: 12),
                    Expanded(child: Text('No events scheduled for this day.')),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _changeDisplayedMonth(int offset) {
    final nextMonth = DateTime(_displayedYear, _displayedMonthNumber + offset);
    setState(() {
      _displayedYear = nextMonth.year;
      _displayedMonthNumber = nextMonth.month;
    });
  }

  Widget _buildCalendarGrid() {
    final firstOfMonth = DateTime(_displayedYear, _displayedMonthNumber);
    final leadingDays = firstOfMonth.weekday - DateTime.monday;
    final daysInMonth = DateTime(
      _displayedYear,
      _displayedMonthNumber + 1,
      0,
    ).day;
    final cellCount = ((leadingDays + daysInMonth + 6) ~/ 7) * 7;
    final firstVisibleDay = DateTime(
      _displayedYear,
      _displayedMonthNumber,
      1 - leadingDays,
    );

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: cellCount,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 7,
        childAspectRatio: 0.9,
      ),
      itemBuilder: (context, index) {
        final date = DateTime(
          firstVisibleDay.year,
          firstVisibleDay.month,
          firstVisibleDay.day + index,
        );
        return _buildCalendarDay(date);
      },
    );
  }

  Widget _buildCalendarDay(DateTime date) {
    final isCurrentMonth =
        date.year == _displayedYear && date.month == _displayedMonthNumber;
    final isSelected = _sameDay(date, _selectedDate);
    final isToday = _sameDay(date, DateTime.now());
    final hasEvents = _eventsForDate(date).isNotEmpty;
    final colorScheme = Theme.of(context).colorScheme;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() {
        _selectedDate = date;
        if (!isCurrentMonth) {
          _displayedYear = date.year;
          _displayedMonthNumber = date.month;
        }
      }),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isSelected ? colorScheme.primary : null,
              shape: BoxShape.circle,
              border: isToday && !isSelected
                  ? Border.all(color: colorScheme.primary)
                  : null,
            ),
            child: Text(
              '${date.day}',
              style: TextStyle(
                color: isSelected
                    ? colorScheme.onPrimary
                    : isCurrentMonth
                    ? null
                    : Colors.grey,
                fontWeight: isSelected || isToday ? FontWeight.bold : null,
              ),
            ),
          ),
          const SizedBox(height: 3),
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              color: hasEvents
                  ? isSelected
                        ? colorScheme.primary
                        : colorScheme.tertiary
                  : Colors.transparent,
              shape: BoxShape.circle,
            ),
          ),
        ],
      ),
    );
  }

  List<Map<String, dynamic>> _eventsForDate(DateTime date) =>
      _calendarEvents.where((event) {
        final eventDate = DateTime.tryParse(
          event['eventDate']?.toString() ?? '',
        );
        return eventDate != null && _sameDay(eventDate, date);
      }).toList();

  bool _sameDay(DateTime first, DateTime second) =>
      first.year == second.year &&
      first.month == second.month &&
      first.day == second.day;

  Widget _buildCalendarEventCard(Map<String, dynamic> event) {
    final eventTime = event['isAllDay'] == true
        ? 'All day'
        : [
            event['startTime']?.toString(),
            event['endTime']?.toString(),
          ].where((value) => value != null && value.isNotEmpty).join(' - ');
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
            if (eventTime.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(eventTime, style: Theme.of(context).textTheme.labelMedium),
            ],
            if (classLabel.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(classLabel, style: Theme.of(context).textTheme.labelMedium),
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
