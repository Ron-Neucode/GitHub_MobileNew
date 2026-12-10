import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../../config/api_config.dart';
import '../../providers/auth_provider.dart';
import '../../services/data_sync_service.dart';
import '../../theme/app_theme.dart';

class StudyLoadScreen extends StatefulWidget {
  const StudyLoadScreen({super.key, this.isActive = true});

  final bool isActive;

  @override
  State<StudyLoadScreen> createState() => _StudyLoadScreenState();
}

class _StudyLoadScreenState extends State<StudyLoadScreen>
    with SingleTickerProviderStateMixin, DataSyncAware<StudyLoadScreen> {
  static const _programs = ['BSIT', 'BSCS', 'BSBA', 'BSA', 'BSHM'];
  static const _yearLevels = [1, 2, 3, 4];
  static const _semesters = [1, 2, 3];

  late final TabController _tabController;
  bool _isLoadingMyStudyLoad = true;
  bool _isLoadingPreview = false;
  bool _hasRequestedPreview = false;
  bool _requiresSignIn = false;
  String? _myStudyLoadError;
  String? _previewError;
  String? _currentProgramCode;
  String? _sectionCode;
  int? _currentYearLevel;
  int? _currentSemester;
  String _previewProgram = 'BSIT';
  int _previewYearLevel = 1;
  int _previewSemester = 1;
  List<Map<String, dynamic>> _mySubjects = [];
  List<Map<String, dynamic>> _previewSubjects = [];

  @override
  bool get isDataSyncActive => widget.isActive;

  @override
  void onDataSync() {
    if (_isLoadingMyStudyLoad) return;
    _loadMyStudyLoad();
    if (_hasRequestedPreview && !_isLoadingPreview) {
      _loadCurriculumPreview();
    }
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this)
      ..addListener(_onTabChanged);
    if (widget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadMyStudyLoad();
      });
    }
  }

  @override
  void didUpdateWidget(covariant StudyLoadScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _loadMyStudyLoad();
      if (_hasRequestedPreview) _loadCurriculumPreview();
    }
  }

  @override
  void dispose() {
    _tabController
      ..removeListener(_onTabChanged)
      ..dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (_tabController.index == 1 &&
        !_tabController.indexIsChanging &&
        !_hasRequestedPreview) {
      _loadCurriculumPreview();
    }
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final uri = Uri.parse('${ApiConfig.baseUrl}/api/$path');
    return query == null ? uri : uri.replace(queryParameters: query);
  }

  Map<String, String>? _headers() {
    final token = context.read<AuthProvider>().token;
    if (token == null || token.isEmpty) return null;
    return {'Accept': 'application/json', 'Authorization': 'Bearer $token'};
  }

  Future<void> _loadMyStudyLoad() async {
    if (!mounted) return;
    setState(() {
      _isLoadingMyStudyLoad = true;
      _myStudyLoadError = null;
      _requiresSignIn = false;
    });

    try {
      final headers = _headers();
      if (headers == null) {
        _setStudyLoadError(
          'Please sign in first before viewing your study load.',
        );
        return;
      }

      final termResponse = await http.get(
        _uri('StudentStudyLoadSchedules/current-term'),
        headers: headers,
      );
      if (termResponse.statusCode != 200) {
        _setStudyLoadError(
          _responseMessage(termResponse) ??
              'Unable to load your current enrolled term. Status: ${termResponse.statusCode}.',
          requiresSignIn: termResponse.statusCode == 401,
        );
        return;
      }

      final decodedTerm = jsonDecode(termResponse.body);
      if (decodedTerm is! Map) {
        throw const FormatException(
          'Invalid current term data returned by the server.',
        );
      }
      final term = Map<String, dynamic>.from(decodedTerm);
      final programCode = term['programCode']?.toString().toUpperCase();
      final yearLevel = _toInt(term['yearLevel']);
      final semester = _toInt(term['semester']);
      if (programCode == null || yearLevel == null || semester == null) {
        throw const FormatException(
          'Invalid current term data returned by the server.',
        );
      }

      if (!mounted) return;
      setState(() {
        _currentProgramCode = programCode;
        _currentYearLevel = yearLevel;
        _currentSemester = semester;
        _sectionCode = term['sectionCode']?.toString();
      });

      final officialResponse = await http.get(
        _uri('StudentStudyLoadSchedules/official', {
          'programCode': programCode,
          'yearLevel': yearLevel.toString(),
          'semester': semester.toString(),
        }),
        headers: headers,
      );
      if (officialResponse.statusCode != 200) {
        _setStudyLoadError(
          _responseMessage(officialResponse) ??
              'Failed to load your official study load. Status: ${officialResponse.statusCode}.',
          requiresSignIn: officialResponse.statusCode == 401,
        );
        return;
      }

      final subjects = _decodeList(officialResponse.body);
      if (!mounted) return;
      setState(() {
        _mySubjects = subjects;
        _myStudyLoadError = null;
        _isLoadingMyStudyLoad = false;
      });
    } on FormatException catch (error) {
      _setStudyLoadError(error.message);
    } catch (error) {
      _setStudyLoadError('Error loading your study load: $error');
    }
  }

  Future<void> _loadCurriculumPreview() async {
    if (!mounted) return;
    setState(() {
      _hasRequestedPreview = true;
      _isLoadingPreview = true;
      _previewError = null;
      _requiresSignIn = false;
    });

    try {
      final headers = _headers();
      if (headers == null) {
        _setPreviewError('Your session has expired. Please log in again.');
        return;
      }

      final response = await http.get(
        _uri('StudyLoads', {
          'programCode': _previewProgram,
          'yearLevel': _previewYearLevel.toString(),
          'semester': _previewSemester.toString(),
        }),
        headers: headers,
      );
      if (response.statusCode != 200) {
        _setPreviewError(
          _responseMessage(response) ??
              'Failed to load curriculum preview. Status: ${response.statusCode}.',
          requiresSignIn: response.statusCode == 401,
        );
        return;
      }

      final subjects = _decodeList(response.body);
      if (!mounted) return;
      setState(() {
        _previewSubjects = subjects;
        _previewError = null;
        _isLoadingPreview = false;
      });
    } on FormatException catch (error) {
      _setPreviewError(error.message);
    } catch (error) {
      _setPreviewError('Error loading curriculum preview: $error');
    }
  }

  void _setStudyLoadError(String message, {bool requiresSignIn = false}) {
    if (!mounted) return;
    setState(() {
      _mySubjects = [];
      _myStudyLoadError = message;
      _requiresSignIn = requiresSignIn;
      _isLoadingMyStudyLoad = false;
    });
  }

  void _setPreviewError(String message, {bool requiresSignIn = false}) {
    if (!mounted) return;
    setState(() {
      _previewSubjects = [];
      _previewError = message;
      _requiresSignIn = requiresSignIn;
      _isLoadingPreview = false;
    });
  }

  String? _responseMessage(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) return decoded['message']?.toString();
    } on FormatException {
      return null;
    }
    return null;
  }

  List<Map<String, dynamic>> _decodeList(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! List) {
      throw const FormatException('The server returned an invalid study load.');
    }
    return decoded.map((item) {
      if (item is! Map) {
        throw const FormatException(
          'The server returned an invalid study load.',
        );
      }
      return Map<String, dynamic>.from(item);
    }).toList();
  }

  int? _toInt(dynamic value) {
    if (value is int) return value;
    return int.tryParse(value?.toString() ?? '');
  }

  double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  double _unitsFor(Map<String, dynamic> subject) {
    final total = subject['totalUnits'];
    if (total != null) return _toDouble(total);
    return _toDouble(subject['lecUnits']) + _toDouble(subject['labUnits']);
  }

  double _totalUnits(List<Map<String, dynamic>> subjects) =>
      subjects.fold(0, (total, subject) => total + _unitsFor(subject));

  bool _hasValue(dynamic value) =>
      value != null && value.toString().trim().isNotEmpty;

  bool get _allSchedulesPublished =>
      _hasValue(_sectionCode) &&
      _mySubjects.isNotEmpty &&
      _mySubjects.every(
        (subject) =>
            _hasValue(subject['section']) &&
            _hasValue(subject['professorName']) &&
            _hasValue(subject['days']) &&
            _hasValue(subject['startTime']) &&
            _hasValue(subject['endTime']) &&
            _hasValue(subject['room']),
      );

  String _yearLabel(int? year) {
    switch (year) {
      case 1:
        return '1st Year';
      case 2:
        return '2nd Year';
      case 3:
        return '3rd Year';
      case 4:
        return '4th Year';
      default:
        return '${year ?? '-'}th Year';
    }
  }

  String _semesterLabel(int? semester) {
    switch (semester) {
      case 1:
        return '1st Semester';
      case 2:
        return '2nd Semester';
      case 3:
        return 'Summer';
      default:
        return 'Semester ${semester ?? '-'}';
    }
  }

  String _formatTime(dynamic value) {
    final time = value?.toString() ?? '';
    return time.length > 5 ? time.substring(0, 5) : time;
  }

  Future<void> _signInAgain() async {
    await context.read<AuthProvider>().logout();
  }

  BoxDecoration _cardDecoration() => BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(14),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.08),
        blurRadius: 8,
        offset: const Offset(0, 4),
      ),
    ],
  );

  Widget _buildStudentCard(AuthProvider authProvider) => Container(
    padding: const EdgeInsets.all(16),
    decoration: _cardDecoration(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Student: ${authProvider.fullName?.trim().isNotEmpty == true ? authProvider.fullName : 'Student'}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Text(
          'Email: ${authProvider.email?.trim().isNotEmpty == true ? authProvider.email : 'Not available'}',
          style: const TextStyle(fontSize: 14, color: Color(0xFF475569)),
        ),
      ],
    ),
  );

  Widget _buildCurrentTermCard() => Container(
    padding: const EdgeInsets.all(16),
    decoration: _cardDecoration(),
    child: Row(
      children: [
        CircleAvatar(
          backgroundColor: AppColors.cerulean,
          child: const Icon(Icons.school, color: Colors.white),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Current Enrolled Term',
                style: TextStyle(
                  fontSize: 13,
                  color: Color(0xFF64748B),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _currentProgramCode == null
                    ? 'Current enrolled term is not available.'
                    : '$_currentProgramCode • ${_yearLabel(_currentYearLevel)} • ${_semesterLabel(_currentSemester)}',
                style: const TextStyle(
                  fontSize: 16,
                  color: AppColors.deepCerulean,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (_hasValue(_sectionCode)) ...[
                const SizedBox(height: 4),
                Text(
                  'Assigned section: $_sectionCode',
                  style: const TextStyle(
                    color: AppColors.cerulean,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );

  Widget _buildPublicationCard() {
    final published = _allSchedulesPublished;
    final color = published ? const Color(0xFF15803D) : const Color(0xFFC2410C);
    final message = published
        ? 'The Registrar has published the class schedule for all subjects in section $_sectionCode.'
        : _currentProgramCode != null && !_hasValue(_sectionCode)
        ? 'You are enrolled, but the system has not assigned your section yet. Contact the Registrar for assistance.'
        : 'The Registrar has not published complete class schedule details for every subject in your section yet.';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        border: Border.all(color: color.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                published ? Icons.check_circle : Icons.info_outline,
                color: color,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Official Class Schedule: ${published ? 'Published' : 'Not Published'}',
                  style: TextStyle(
                    color: color,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            message,
            style: const TextStyle(
              color: Color(0xFF1E293B),
              fontSize: 14,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryCard({
    required int subjects,
    required double totalUnits,
  }) => Row(
    children: [
      Expanded(
        child: _buildSummaryItem(
          label: 'Subjects',
          value: '$subjects',
          color: AppColors.cerulean,
          icon: Icons.menu_book,
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: _buildSummaryItem(
          label: 'Total Units',
          value: totalUnits.toStringAsFixed(2),
          color: const Color(0xFF16A34A),
          icon: Icons.calculate,
        ),
      ),
    ],
  );

  Widget _buildSummaryItem({
    required String label,
    required String value,
    required Color color,
    required IconData icon,
  }) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      children: [
        Icon(icon, color: color, size: 23),
        const SizedBox(height: 7),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 19,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 3),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    ),
  );

  Widget _buildSubjectCard(
    Map<String, dynamic> subject, {
    required bool showSchedule,
  }) {
    final code = subject['subjectCode']?.toString() ?? '-';
    final title = subject['subjectTitle']?.toString() ?? '-';
    final lectureUnits = _toDouble(subject['lecUnits']);
    final laboratoryUnits = _toDouble(subject['labUnits']);
    final totalUnits = _unitsFor(subject);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.paleCerulean,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.menu_book,
                  color: AppColors.deepCerulean,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      code,
                      style: const TextStyle(
                        color: AppColors.cerulean,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      title,
                      style: const TextStyle(
                        color: Color(0xFF1E293B),
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${totalUnits.toStringAsFixed(2)} units',
                  style: const TextStyle(
                    color: Color(0xFF15803D),
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Lecture Units: ${lectureUnits.toStringAsFixed(2)} • Laboratory Units: ${laboratoryUnits.toStringAsFixed(2)}',
            style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
          ),
          if (showSchedule) ...[
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth < 430 ? 2 : 3;
                final width =
                    (constraints.maxWidth - (columns - 1) * 9) / columns;
                final time =
                    _hasValue(subject['startTime']) &&
                        _hasValue(subject['endTime'])
                    ? '${_formatTime(subject['startTime'])}–${_formatTime(subject['endTime'])}'
                    : null;
                final details = <(String, dynamic)>[
                  ('Section', subject['section']),
                  ('Professor', subject['professorName']),
                  ('Days', subject['days']),
                  ('Time', time),
                  ('Room', subject['room']),
                ];
                return Wrap(
                  spacing: 9,
                  runSpacing: 9,
                  children: details.map((detail) {
                    final hasValue = _hasValue(detail.$2);
                    return SizedBox(
                      width: width,
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              detail.$1,
                              style: const TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              hasValue ? detail.$2.toString() : 'Not published',
                              style: TextStyle(
                                color: hasValue
                                    ? const Color(0xFF1E293B)
                                    : const Color(0xFF94A3B8),
                                fontSize: 13,
                                fontWeight: hasValue
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildErrorBox(String message) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF1F2),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFFECACA)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message, style: const TextStyle(color: Color(0xFFB91C1C))),
        if (_requiresSignIn) ...[
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: _signInAgain,
            child: const Text('Sign in again'),
          ),
        ],
      ],
    ),
  );

  Widget _buildEmptyBox({required String title, required String message}) =>
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(22),
        decoration: _cardDecoration(),
        child: Column(
          children: [
            const Icon(Icons.info_outline, size: 40, color: Color(0xFFC2410C)),
            const SizedBox(height: 10),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFF1E293B),
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF64748B), height: 1.4),
            ),
          ],
        ),
      );

  Widget _buildMyStudyLoadTab(AuthProvider authProvider) => RefreshIndicator(
    onRefresh: _loadMyStudyLoad,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        _buildStudentCard(authProvider),
        const SizedBox(height: 14),
        _buildCurrentTermCard(),
        const SizedBox(height: 14),
        _buildPublicationCard(),
        const SizedBox(height: 14),
        _buildSummaryCard(
          subjects: _mySubjects.length,
          totalUnits: _totalUnits(_mySubjects),
        ),
        const SizedBox(height: 20),
        const Text(
          'Official Subjects and Schedule Details',
          style: TextStyle(
            color: Color(0xFF1E293B),
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 7),
        const Text(
          'These subjects and class schedules belong to your assigned section.',
          style: TextStyle(
            color: Color(0xFF475569),
            fontSize: 13,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 14),
        if (_isLoadingMyStudyLoad)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          )
        else if (_myStudyLoadError != null)
          _buildErrorBox(_myStudyLoadError!)
        else if (_mySubjects.isEmpty)
          _buildEmptyBox(
            title: 'No study load available yet.',
            message:
                'No curriculum subjects are configured for $_currentProgramCode, Year $_currentYearLevel, Semester $_currentSemester. Contact the Registrar if this term should have subjects.',
          )
        else
          ..._mySubjects.map(
            (subject) => _buildSubjectCard(subject, showSchedule: true),
          ),
      ],
    ),
  );

  Widget _buildPreviewFilterCard() => Container(
    padding: const EdgeInsets.all(16),
    decoration: _cardDecoration(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Curriculum Preview',
          style: TextStyle(
            color: Color(0xFF1E293B),
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'You may browse other subjects here, but schedule submission is disabled in this tab.',
          style: TextStyle(color: Color(0xFF64748B), fontSize: 13, height: 1.4),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: _previewProgram,
          decoration: const InputDecoration(
            labelText: 'Program',
            border: OutlineInputBorder(),
            filled: true,
            fillColor: Color(0xFFF8FAFC),
          ),
          items: _programs
              .map(
                (program) =>
                    DropdownMenuItem(value: program, child: Text(program)),
              )
              .toList(),
          onChanged: _isLoadingPreview
              ? null
              : (value) {
                  if (value != null) {
                    setState(() => _previewProgram = value);
                  }
                },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          initialValue: _previewYearLevel,
          decoration: const InputDecoration(
            labelText: 'Year Level',
            border: OutlineInputBorder(),
            filled: true,
            fillColor: Color(0xFFF8FAFC),
          ),
          items: _yearLevels
              .map(
                (year) => DropdownMenuItem(
                  value: year,
                  child: Text(_yearLabel(year)),
                ),
              )
              .toList(),
          onChanged: _isLoadingPreview
              ? null
              : (value) {
                  if (value != null) {
                    setState(() => _previewYearLevel = value);
                  }
                },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          initialValue: _previewSemester,
          decoration: const InputDecoration(
            labelText: 'Semester',
            border: OutlineInputBorder(),
            filled: true,
            fillColor: Color(0xFFF8FAFC),
          ),
          items: _semesters
              .map(
                (semester) => DropdownMenuItem(
                  value: semester,
                  child: Text(_semesterLabel(semester)),
                ),
              )
              .toList(),
          onChanged: _isLoadingPreview
              ? null
              : (value) {
                  if (value != null) {
                    setState(() => _previewSemester = value);
                  }
                },
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _isLoadingPreview ? null : _loadCurriculumPreview,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.cerulean,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            child: Text(
              _isLoadingPreview ? 'Loading Preview...' : 'Load Preview',
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildReadOnlyNotice() => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF7ED),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFFED7AA)),
    ),
    child: const Row(
      children: [
        Icon(Icons.visibility, color: Color(0xFFC2410C)),
        SizedBox(width: 10),
        Expanded(
          child: Text(
            'Read-only preview. You can view subjects here, but you cannot submit schedules from this tab.',
            style: TextStyle(
              color: Color(0xFF7C2D12),
              fontWeight: FontWeight.w600,
              height: 1.4,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildCurriculumPreviewTab() => RefreshIndicator(
    onRefresh: _loadCurriculumPreview,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        _buildPreviewFilterCard(),
        const SizedBox(height: 14),
        _buildReadOnlyNotice(),
        const SizedBox(height: 14),
        _buildSummaryCard(
          subjects: _previewSubjects.length,
          totalUnits: _totalUnits(_previewSubjects),
        ),
        const SizedBox(height: 20),
        const Text(
          'Curriculum Subjects',
          style: TextStyle(
            color: Color(0xFF1E293B),
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 7),
        const Text(
          'Curriculum preview shows subjects and units only. Class schedules are specific to your assigned section.',
          style: TextStyle(color: Color(0xFF64748B), fontSize: 13, height: 1.4),
        ),
        const SizedBox(height: 14),
        if (_isLoadingPreview)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          )
        else if (_previewError != null)
          _buildErrorBox(_previewError!)
        else if (_previewSubjects.isEmpty)
          _buildEmptyBox(
            title: 'No subjects found.',
            message:
                'No curriculum subjects were found for the selected program, year level, and semester.',
          )
        else
          ..._previewSubjects.map(
            (subject) => _buildSubjectCard(subject, showSchedule: false),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    if (!authProvider.isAuthenticated) {
      return Scaffold(
        appBar: AppBar(title: const Text('Study Load')),
        backgroundColor: AppColors.canvas,
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Please sign in first before viewing your study load.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: const Text('Study Load'),
        automaticallyImplyLeading: false,
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(Icons.fact_check), text: 'My Study Load'),
            Tab(icon: Icon(Icons.visibility), text: 'Curriculum Preview'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildMyStudyLoadTab(authProvider),
          _buildCurriculumPreviewTab(),
        ],
      ),
    );
  }
}
