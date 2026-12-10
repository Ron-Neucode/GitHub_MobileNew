import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../../config/api_config.dart';
import '../../models/enrollment.dart';
import '../../providers/auth_provider.dart';
import '../../theme/app_theme.dart';

class ContinuingEnrollment extends StatefulWidget {
  final Map<String, dynamic>? existingDraft;
  final Map<String, dynamic>? previousApplication;

  const ContinuingEnrollment({
    super.key,
    this.existingDraft,
    this.previousApplication,
  });

  @override
  State<ContinuingEnrollment> createState() => _ContinuingEnrollmentState();
}

class _ContinuingEnrollmentState extends State<ContinuingEnrollment> {
  final _formKey = GlobalKey<FormState>();

  String? _selectedYear;
  int? _selectedSemester;
  String? _selectedProgram;
  Schedule _preferredSchedule = Schedule.morning;
  String? _selectedGender;

  Uint8List? _clearanceBytes;
  String? _clearanceFileName;

  bool _isLoading = false;
  bool _isLoadingCurrentTerm = true;
  bool _isAutoSaving = false;
  bool _saveAgain = false;
  String? _currentTermError;
  String _draftSaveStatus = 'Changes save automatically.';
  int? _nextYearLevel;
  int? _nextSemester;
  String? _savedDraftId;
  Timer? _autoSaveTimer;
  Completer<void>? _autoSaveCompleter;
  Future<void>? _personalInfoLoad;

  Map<String, dynamic>? get _sourceApplication =>
      widget.existingDraft ?? widget.previousApplication;

  final List<String> _availableYears = const [
    'First Year',
    'Second Year',
    'Third Year',
    'Fourth Year',
  ];

  final List<String> _availablePrograms = const [
    'Bachelor of Science in Information Technology (BSIT)',
    'Bachelor of Science in Computer Science (BSCS)',
    'Bachelor of Science in Business Administration (BSBA)',
    'Bachelor of Science in Accountancy (BSA)',
    'Bachelor of Science in Hospitality Management (BSHM)',
  ];

  @override
  void initState() {
    super.initState();
    final draft = widget.existingDraft;
    final source = _sourceApplication;
    if (draft != null) {
      _savedDraftId = draft['id']?.toString();
      final yearLevel = int.tryParse(draft['yearLevel']?.toString() ?? '');
      if (yearLevel != null &&
          yearLevel >= 1 &&
          yearLevel <= _availableYears.length) {
        _selectedYear = _availableYears[yearLevel - 1];
      }
      _selectedSemester = int.tryParse(draft['semester']?.toString() ?? '');
    }
    if (source != null) {
      final programCode = source['programCode']?.toString() ?? '';
      _selectedProgram = _availablePrograms.cast<String?>().firstWhere(
        (program) => program?.contains('($programCode)') ?? false,
        orElse: () => null,
      );
      _selectedGender = switch (source['gender']
          ?.toString()
          .trim()
          .toLowerCase()) {
        'male' => 'Male',
        'female' => 'Female',
        _ => null,
      };
      _preferredSchedule = switch (source['preferredSchedule']
          ?.toString()
          .toLowerCase()) {
        'afternoon' => Schedule.afternoon,
        'evening' => Schedule.evening,
        _ => Schedule.morning,
      };
    }
    _personalInfoLoad = _loadPersonalInformation();
    _loadNextEnrollmentTerm();
  }

  @override
  void dispose() {
    _autoSaveTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadPersonalInformation() async {
    final authProvider = context.read<AuthProvider>();
    final loaded = await authProvider.refreshProfile();
    if (!mounted) return;
    if (!loaded) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            authProvider.errorMessage ?? 'Could not load your profile.',
          ),
        ),
      );
      return;
    }

    _scheduleDraftAutoSave();
  }

  Future<void> _loadNextEnrollmentTerm() async {
    try {
      final token = context.read<AuthProvider>().token;
      if (token == null || token.isEmpty) {
        throw StateError(
          'Please sign in again to load your current enrollment term.',
        );
      }

      final response = await http.get(
        Uri.parse(
          '${ApiConfig.baseUrl}/api/StudentStudyLoadSchedules/current-term',
        ),
        headers: {
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );
      if (response.statusCode == 401) {
        throw StateError('Your session expired. Please sign in again.');
      }
      if (response.statusCode != 200) {
        throw StateError(
          'Unable to load your current enrollment term (HTTP ${response.statusCode}).',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map) {
        throw const FormatException(
          'Invalid current enrollment term returned by the server.',
        );
      }
      final term = Map<String, dynamic>.from(decoded);
      final currentYear = int.tryParse(term['yearLevel']?.toString() ?? '');
      final currentSemester = int.tryParse(term['semester']?.toString() ?? '');
      if (currentYear == null || currentSemester == null) {
        throw const FormatException(
          'Invalid current enrollment term returned by the server.',
        );
      }

      final nextTerm = _getNextEnrollmentTerm(currentYear, currentSemester);
      final draft = widget.existingDraft;
      if (draft != null) {
        final draftYear = int.tryParse(draft['yearLevel']?.toString() ?? '');
        final draftSemester = int.tryParse(draft['semester']?.toString() ?? '');
        if (draftYear != nextTerm.yearLevel ||
            draftSemester != nextTerm.semester) {
          // The draft will be updated through the draft-edit endpoint when it is submitted.
        }
      }

      if (!mounted) return;
      setState(() {
        _nextYearLevel = nextTerm.yearLevel;
        _nextSemester = nextTerm.semester;
        _selectedYear = _availableYears[nextTerm.yearLevel - 1];
        _selectedSemester = nextTerm.semester;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _currentTermError = error is StateError || error is FormatException
            ? error
                  .toString()
                  .replaceFirst('Bad state: ', '')
                  .replaceFirst('FormatException: ', '')
            : 'Unable to load your next enrollment term: $error';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingCurrentTerm = false;
        });
        if (_currentTermError == null) {
          _scheduleDraftAutoSave();
        }
      }
    }
  }

  void _scheduleDraftAutoSave() {
    if (!mounted || _isLoading || _isLoadingCurrentTerm) return;

    final blockReason = _draftAutoSaveBlockReason();
    if (blockReason != null) {
      setState(() {
        _draftSaveStatus = blockReason;
      });
      return;
    }

    if (_isAutoSaving) {
      _saveAgain = true;
      return;
    }

    _autoSaveTimer?.cancel();
    setState(() {
      _draftSaveStatus = 'Unsaved changes. Saving automatically…';
    });
    _autoSaveTimer = Timer(
      const Duration(milliseconds: 700),
      _saveDraftAutomatically,
    );
  }

  String? _draftAutoSaveBlockReason() {
    if (_currentTermError != null) return _currentTermError;
    if (_nextYearLevel == null || _nextSemester == null) {
      return 'Waiting for your next enrollment term…';
    }
    if (_selectedGender == null || _selectedGender!.isEmpty) {
      return 'Select your gender to start automatic saving.';
    }
    if (_selectedProgram == null || _selectedProgram!.isEmpty) {
      return 'Select your program to start automatic saving.';
    }

    final authProvider = context.read<AuthProvider>();
    final source = _sourceApplication;
    final firstName = _applicationOrProfile(
      source?['firstName']?.toString(),
      authProvider.firstName,
    );
    final lastName = _applicationOrProfile(
      source?['lastName']?.toString(),
      authProvider.lastName,
    );
    final phoneNumber = _applicationOrProfile(
      source?['phoneNumber']?.toString(),
      authProvider.phoneNumber,
    );
    final address = _applicationOrProfile(
      source?['address']?.toString(),
      authProvider.address,
    );
    final birthDate =
        authProvider.birthDate ??
        DateTime.tryParse(source?['birthDate']?.toString() ?? '');
    if ((firstName ?? '').trim().isEmpty ||
        (lastName ?? '').trim().isEmpty ||
        (phoneNumber ?? '').trim().isEmpty ||
        (address ?? '').trim().isEmpty ||
        birthDate == null) {
      return 'Complete your personal information to start automatic saving.';
    }
    final token = authProvider.token;
    if (token == null || token.isEmpty) {
      return 'Sign in again to save your enrollment automatically.';
    }
    return null;
  }

  Map<String, dynamic> _buildApplicationRequest() {
    final authProvider = context.read<AuthProvider>();
    final source = _sourceApplication;
    final firstName = _applicationOrProfile(
      source?['firstName']?.toString(),
      authProvider.firstName,
    );
    final lastName = _applicationOrProfile(
      source?['lastName']?.toString(),
      authProvider.lastName,
    );
    final phoneNumber = _applicationOrProfile(
      source?['phoneNumber']?.toString(),
      authProvider.phoneNumber,
    );
    final address = _applicationOrProfile(
      source?['address']?.toString(),
      authProvider.address,
    );
    final birthDate =
        authProvider.birthDate ??
        DateTime.tryParse(source?['birthDate']?.toString() ?? '');
    final gender = _selectedGender;
    final program = _selectedProgram;
    final yearLevel = _nextYearLevel;
    final semester = _nextSemester;

    if (firstName == null ||
        lastName == null ||
        phoneNumber == null ||
        address == null ||
        birthDate == null ||
        gender == null ||
        program == null ||
        yearLevel == null ||
        semester == null) {
      throw StateError(
        'Complete your personal information, gender, and program before saving.',
      );
    }

    return {
      'studentType': 'Continuing',
      'programCode': _programToCode(program),
      'yearLevel': yearLevel,
      'semester': semester,
      'preferredSchedule': _scheduleToApi(_preferredSchedule),
      'isIrregular': widget.existingDraft?['isIrregular'] ?? false,
      'retakeCourses': const <Map<String, dynamic>>[],
      'firstName': firstName.trim(),
      'lastName': lastName.trim(),
      'phoneNumber': phoneNumber.trim(),
      'address': address.trim(),
      'birthDate': birthDate.toIso8601String(),
      'gender': gender,
      'guardianFirstName': null,
      'guardianLastName': null,
      'guardianRelationship': null,
      'guardianContactNumber': null,
      'guardianAddress': null,
    };
  }

  String? _applicationOrProfile(
    String? applicationValue,
    String? profileValue,
  ) {
    if (profileValue != null && profileValue.trim().isNotEmpty) {
      return profileValue;
    }
    return applicationValue;
  }

  Future<void> _saveDraftAutomatically() async {
    if (!mounted || _isLoading) return;
    if (_isAutoSaving) {
      _saveAgain = true;
      return;
    }

    final token = context.read<AuthProvider>().token;
    if (token == null || token.isEmpty) {
      setState(() {
        _draftSaveStatus = 'Sign in again to save your enrollment.';
      });
      return;
    }

    final completer = Completer<void>();
    _autoSaveCompleter = completer;
    _isAutoSaving = true;
    setState(() {
      _draftSaveStatus = 'Saving your enrollment…';
    });

    try {
      do {
        _saveAgain = false;
        await _persistDraft(token, _buildApplicationRequest());
      } while (_saveAgain && mounted);
      if (mounted) {
        setState(() {
          _draftSaveStatus = 'Draft saved automatically.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _draftSaveStatus = 'Auto-save failed: $error';
        });
      }
    } finally {
      _isAutoSaving = false;
      _autoSaveCompleter = null;
      completer.complete();
    }
  }

  Future<void> _persistDraft(
    String token,
    Map<String, dynamic> requestBody,
  ) async {
    final existingId = _savedDraftId ?? widget.existingDraft?['id']?.toString();
    final isNewDraft = existingId == null || existingId.isEmpty;
    final response = isNewDraft
        ? await http.post(
            Uri.parse('${ApiConfig.baseUrl}/api/Applications'),
            headers: {
              'Content-Type': 'application/json',
              'Accept': '*/*',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(requestBody),
          )
        : await http.put(
            Uri.parse(
              '${ApiConfig.baseUrl}/api/Applications/$existingId/draft',
            ),
            headers: {
              'Content-Type': 'application/json',
              'Accept': '*/*',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(requestBody),
          );

    if (isNewDraft
        ? response.statusCode != 200 && response.statusCode != 201
        : response.statusCode != 200) {
      throw _EnrollmentRequestException(
        response.statusCode,
        'Draft save failed: ${response.body}',
      );
    }

    if (isNewDraft) {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) {
        throw const FormatException('The API returned an invalid draft.');
      }
      final id =
          decoded['id']?.toString() ?? decoded['applicationId']?.toString();
      if (id == null || id.isEmpty) {
        throw const FormatException('The API did not return a draft ID.');
      }
      _savedDraftId = id;
    } else {
      _savedDraftId = existingId;
    }
  }

  ({int yearLevel, int semester}) _getNextEnrollmentTerm(
    int currentYear,
    int currentSemester,
  ) {
    if (currentYear < 1 ||
        currentYear > 4 ||
        currentSemester < 1 ||
        currentSemester > 2) {
      throw const FormatException(
        'Your current enrollment term is not supported. Contact the Registrar.',
      );
    }

    if (currentSemester == 1) {
      return (yearLevel: currentYear, semester: 2);
    }
    if (currentYear == 4) {
      throw StateError(
        'No next Continuing enrollment term is available after your current term. Contact the Registrar.',
      );
    }
    return (yearLevel: currentYear + 1, semester: 1);
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.existingDraft != null) ...[
              const Card(
                color: Color(0xFFFFF7ED),
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'This saved draft can be updated for the next eligible term. Re-upload your clearance, then submit it.',
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            _buildSectionTitle('Check Personal Information'),
            const SizedBox(height: 16),
            _buildPersonalInfoCheck(),
            const SizedBox(height: 24),

            _buildGenderSection(),
            const SizedBox(height: 24),

            _buildSectionTitle('Clearance Upload'),
            const SizedBox(height: 16),
            _buildClearanceSection(),
            const SizedBox(height: 24),

            _buildSectionTitle('Program and Next Enrollment Term'),
            const SizedBox(height: 16),
            _buildProgramYearSection(),
            const SizedBox(height: 32),

            if (_isLoading)
              const Center(child: CircularProgressIndicator())
            else ...[
              _buildAutoSaveStatus(),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isLoadingCurrentTerm || _currentTermError != null
                      ? null
                      : _submitEnrollment,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.cerulean,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Submit Enrollment',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAutoSaveStatus() {
    final hasError = _draftSaveStatus.startsWith('Auto-save failed:');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(
            hasError
                ? Icons.error_outline
                : _draftSaveStatus.startsWith('Draft saved')
                ? Icons.cloud_done_outlined
                : Icons.cloud_sync_outlined,
            size: 18,
            color: hasError ? Colors.red : AppColors.mutedInk,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _draftSaveStatus,
              style: TextStyle(
                color: hasError ? Colors.red : AppColors.mutedInk,
                fontSize: 13,
              ),
            ),
          ),
          if (hasError)
            TextButton(
              onPressed: _scheduleDraftAutoSave,
              child: const Text('Retry'),
            ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.bold,
        color: Colors.black87,
      ),
    );
  }

  Widget _buildPersonalInfoCheck() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withValues(alpha: 0.1),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          const Text(
            'Please verify your personal information is correct before proceeding.',
            style: TextStyle(fontSize: 16),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _showPersonalInfoDialog,
                  icon: const Icon(Icons.visibility),
                  label: const Text('View Personal Info'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.cerulean,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _showEditPersonalInfoDialog,
                  icon: const Icon(Icons.edit),
                  label: const Text('Edit Info'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange[600],
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGenderSection() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withValues(alpha: 0.1),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: DropdownButtonFormField<String>(
        initialValue: _selectedGender,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Gender',
          prefixIcon: Icon(Icons.person_outline),
          border: OutlineInputBorder(),
        ),
        items: const [
          DropdownMenuItem(value: 'Male', child: Text('Male')),
          DropdownMenuItem(value: 'Female', child: Text('Female')),
        ],
        onChanged: _isLoading
            ? null
            : (value) {
                setState(() {
                  _selectedGender = value;
                });
                _scheduleDraftAutoSave();
              },
        validator: (value) =>
            value == null || value.isEmpty ? 'Please select your gender' : null,
      ),
    );
  }

  Widget _buildClearanceSection() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withValues(alpha: 0.1),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.red[50],
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.red[200]!),
            ),
            child: Row(
              children: [
                Icon(Icons.warning, color: Colors.red[700]),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'You cannot enroll without your clearance. Please upload your clearance to continue.',
                    style: TextStyle(
                      color: Colors.red,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_clearanceBytes != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.green[50],
                border: Border.all(color: Colors.green[200]!),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(Icons.check_circle, color: Colors.green[700]),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _clearanceFileName ?? 'Clearance uploaded successfully',
                      style: const TextStyle(
                        color: Colors.green,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete, color: Colors.red),
                    onPressed: () {
                      setState(() {
                        _clearanceBytes = null;
                        _clearanceFileName = null;
                      });
                    },
                  ),
                ],
              ),
            )
          else
            ElevatedButton.icon(
              onPressed: _uploadClearance,
              icon: const Icon(Icons.upload_file),
              label: const Text('Upload Clearance'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.cerulean,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 48),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildProgramYearSection() {
    if (_isLoadingCurrentTerm) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_currentTermError != null) {
      return Card(
        color: const Color(0xFFFEF2F2),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            _currentTermError!,
            style: const TextStyle(color: Colors.red),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withValues(alpha: 0.1),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          DropdownButtonFormField<String>(
            initialValue: _selectedYear,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Next Year Level',
              prefixIcon: const Icon(Icons.school),
              border: const OutlineInputBorder(),
              filled: true,
              fillColor: Colors.grey[50],
            ),
            items: [
              DropdownMenuItem<String>(
                value: _availableYears[_nextYearLevel! - 1],
                child: Text(_availableYears[_nextYearLevel! - 1]),
              ),
            ],
            onChanged: _isLoading || widget.existingDraft != null
                ? null
                : (value) {
                    setState(() {
                      _selectedYear = value;
                    });
                    _scheduleDraftAutoSave();
                  },
            validator: (value) {
              if (value == null || value.isEmpty) {
                return 'Please select your year';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<int>(
            initialValue: _selectedSemester,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Next Semester',
              prefixIcon: const Icon(Icons.calendar_month),
              border: const OutlineInputBorder(),
              filled: true,
              fillColor: Colors.grey[50],
            ),
            items: [
              DropdownMenuItem<int>(
                value: _nextSemester,
                child: Text(
                  _nextSemester == 1 ? 'First Semester' : 'Second Semester',
                ),
              ),
            ],
            onChanged: _isLoading || widget.existingDraft != null
                ? null
                : (value) {
                    setState(() {
                      _selectedSemester = value;
                    });
                    _scheduleDraftAutoSave();
                  },
            validator: (value) {
              if (value == null) {
                return 'The next semester is unavailable';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          const Text(
            'Your next year level and semester are based on your current official enrollment.',
            style: TextStyle(color: Colors.black54, fontSize: 12),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _selectedProgram,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Select Program',
              prefixIcon: const Icon(Icons.book),
              border: const OutlineInputBorder(),
              filled: true,
              fillColor: Colors.grey[50],
            ),
            items: _availablePrograms.map((program) {
              return DropdownMenuItem<String>(
                value: program,
                child: Text(program, overflow: TextOverflow.ellipsis),
              );
            }).toList(),
            onChanged: _isLoading || widget.existingDraft != null
                ? null
                : (value) {
                    setState(() {
                      _selectedProgram = value;
                    });
                    _scheduleDraftAutoSave();
                  },
            validator: (value) {
              if (value == null || value.isEmpty) {
                return 'Please select a program';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<Schedule>(
            initialValue: _preferredSchedule,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Preferred Schedule',
              prefixIcon: const Icon(Icons.schedule),
              border: const OutlineInputBorder(),
              filled: true,
              fillColor: Colors.grey[50],
            ),
            items: Schedule.values.map((schedule) {
              return DropdownMenuItem<Schedule>(
                value: schedule,
                child: Text(_getScheduleDisplay(schedule)),
              );
            }).toList(),
            onChanged: _isLoading || widget.existingDraft != null
                ? null
                : (value) {
                    setState(() {
                      _preferredSchedule = value!;
                    });
                    _scheduleDraftAutoSave();
                  },
          ),
        ],
      ),
    );
  }

  Future<void> _uploadClearance() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );

    if (result.isNotEmpty) {
      final file = result.first;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _clearanceBytes = bytes;
        _clearanceFileName = file.name;
      });
    }
  }

  Future<void> _uploadRequirementFile({
    required String token,
    required String applicationId,
    required String requirementType,
    required Uint8List bytes,
    required String fileName,
  }) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('${ApiConfig.baseUrl}/api/Requirements/upload/$applicationId'),
    );

    request.headers['Authorization'] = 'Bearer $token';
    request.fields['requirementType'] = requirementType;
    request.files.add(
      http.MultipartFile.fromBytes('file', bytes, filename: fileName),
    );

    final streamedResponse = await request.send();
    final responseBody = await streamedResponse.stream.bytesToString();

    if (streamedResponse.statusCode == 401) {
      throw _EnrollmentRequestException(
        streamedResponse.statusCode,
        'Your session expired.',
      );
    }
    if (streamedResponse.statusCode != 200 &&
        streamedResponse.statusCode != 201) {
      throw Exception(
        'Upload failed for $requirementType. '
        'Status: ${streamedResponse.statusCode}\n$responseBody',
      );
    }
  }

  Future<void> _submitEnrollment() async {
    if (_nextYearLevel == null || _nextSemester == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _currentTermError ?? 'The next enrollment term is unavailable.',
          ),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_clearanceBytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please upload your clearance'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final token = authProvider.token;
    if (token == null || token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('You are not logged in. Please log in again.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    Map<String, dynamic> requestBody;
    try {
      requestBody = _buildApplicationRequest();
    } catch (error) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Bad state: ', '')),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      _autoSaveTimer?.cancel();
      await _autoSaveCompleter?.future;
      if (!mounted) return;
      await _persistDraft(token, requestBody);
      final applicationId = _savedDraftId;
      if (applicationId == null || applicationId.isEmpty) {
        throw const FormatException('The saved application ID is missing.');
      }

      await _uploadRequirementFile(
        token: token,
        applicationId: applicationId,
        requirementType: 'Clearance',
        bytes: _clearanceBytes!,
        fileName: _clearanceFileName ?? 'clearance.pdf',
      );

      final submitResponse = await http.post(
        Uri.parse(
          '${ApiConfig.baseUrl}/api/Applications/$applicationId/submit',
        ),
        headers: {'Accept': '*/*', 'Authorization': 'Bearer $token'},
      );

      if (submitResponse.statusCode == 401) {
        throw _EnrollmentRequestException(
          submitResponse.statusCode,
          'Your session expired.',
        );
      }
      if (submitResponse.statusCode != 200 &&
          submitResponse.statusCode != 204) {
        throw Exception(
          'Submit application failed. '
          'Status: ${submitResponse.statusCode}\n${submitResponse.body}',
        );
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Continuing enrollment submitted successfully.'),
          backgroundColor: Colors.green,
        ),
      );

      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      if (e is _EnrollmentRequestException && e.statusCode == 401) {
        await authProvider.logout();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Session expired. Please log in again.'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Continuing enrollment failed: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _showPersonalInfoDialog() async {
    await _personalInfoLoad;
    if (!mounted) return;

    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final source = _sourceApplication;
    final firstName = _applicationOrProfile(
      source?['firstName']?.toString(),
      authProvider.firstName,
    );
    final lastName = _applicationOrProfile(
      source?['lastName']?.toString(),
      authProvider.lastName,
    );
    final phoneNumber = _applicationOrProfile(
      source?['phoneNumber']?.toString(),
      authProvider.phoneNumber,
    );
    final address = _applicationOrProfile(
      source?['address']?.toString(),
      authProvider.address,
    );
    final birthDate =
        authProvider.birthDate ??
        DateTime.tryParse(source?['birthDate']?.toString() ?? '');
    final fullName = [firstName, lastName]
        .where((part) => part != null && part.trim().isNotEmpty)
        .join(' ');

    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Personal Information'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Full Name: ${fullName.isNotEmpty ? fullName : authProvider.fullName ?? 'Unknown'}',
            ),
            const SizedBox(height: 8),
            Text('Email: ${authProvider.email ?? 'Not available'}'),
            const SizedBox(height: 8),
            Text('First Name: ${firstName ?? '-'}'),
            const SizedBox(height: 8),
            Text('Last Name: ${lastName ?? '-'}'),
            const SizedBox(height: 8),
            Text('Phone Number: ${phoneNumber ?? '-'}'),
            const SizedBox(height: 8),
            Text('Address: ${address ?? '-'}'),
            const SizedBox(height: 8),
            Text(
              'Birth Date: ${birthDate != null ? birthDate.toString().split(' ')[0] : '-'}',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showEditPersonalInfoDialog() async {
    await _personalInfoLoad;
    if (!mounted) return;

    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final source = _sourceApplication;

    final firstNameController = TextEditingController(
      text: _applicationOrProfile(
        source?['firstName']?.toString(),
        authProvider.firstName,
      ) ?? '',
    );
    final lastNameController = TextEditingController(
      text: _applicationOrProfile(
        source?['lastName']?.toString(),
        authProvider.lastName,
      ) ?? '',
    );
    final phoneNumberController = TextEditingController(
      text: _applicationOrProfile(
        source?['phoneNumber']?.toString(),
        authProvider.phoneNumber,
      ) ?? '',
    );
    final addressController = TextEditingController(
      text: _applicationOrProfile(
        source?['address']?.toString(),
        authProvider.address,
      ) ?? '',
    );

    DateTime? selectedBirthDate =
        authProvider.birthDate ??
        DateTime.tryParse(source?['birthDate']?.toString() ?? '');

    await showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Edit Personal Information'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: firstNameController,
                      decoration: const InputDecoration(
                        labelText: 'First Name',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: lastNameController,
                      decoration: const InputDecoration(labelText: 'Last Name'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: phoneNumberController,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Phone Number',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: addressController,
                      decoration: const InputDecoration(labelText: 'Address'),
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate:
                              selectedBirthDate ??
                              DateTime.now().subtract(
                                const Duration(days: 365 * 18),
                              ),
                          firstDate: DateTime.now().subtract(
                            const Duration(days: 365 * 100),
                          ),
                          lastDate: DateTime.now().subtract(
                            const Duration(days: 365 * 15),
                          ),
                        );

                        if (picked != null) {
                          setDialogState(() {
                            selectedBirthDate = picked;
                          });
                        }
                      },
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade400),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          selectedBirthDate != null
                              ? 'Birth Date: ${selectedBirthDate!.toString().split(' ')[0]}'
                              : 'Select Birth Date',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    if (firstNameController.text.trim().isEmpty ||
                        lastNameController.text.trim().isEmpty ||
                        phoneNumberController.text.trim().isEmpty ||
                        addressController.text.trim().isEmpty ||
                        selectedBirthDate == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Please complete all fields.'),
                          backgroundColor: Colors.red,
                        ),
                      );
                      return;
                    }

                    final success = await authProvider.updateProfile(
                      firstName: firstNameController.text.trim(),
                      lastName: lastNameController.text.trim(),
                      phoneNumber: phoneNumberController.text.trim(),
                      address: addressController.text.trim(),
                      birthDate: selectedBirthDate!,
                    );

                    if (!mounted) return;
                    if (!dialogContext.mounted) return;

                    if (success) {
                      Navigator.of(dialogContext).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Profile updated successfully.'),
                          backgroundColor: Colors.green,
                        ),
                      );
                      setState(() {});
                      _scheduleDraftAutoSave();
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            authProvider.errorMessage ??
                                'Profile update failed.',
                          ),
                          backgroundColor: Colors.red,
                        ),
                      );
                    }
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );

    firstNameController.dispose();
    lastNameController.dispose();
    phoneNumberController.dispose();
    addressController.dispose();
  }

  String _getScheduleDisplay(Schedule schedule) {
    switch (schedule) {
      case Schedule.morning:
        return 'Morning';
      case Schedule.afternoon:
        return 'Afternoon';
      case Schedule.evening:
        return 'Evening';
    }
  }

  String _scheduleToApi(Schedule schedule) {
    switch (schedule) {
      case Schedule.morning:
        return 'Morning';
      case Schedule.afternoon:
        return 'Afternoon';
      case Schedule.evening:
        return 'Evening';
    }
  }

  String _programToCode(String program) {
    if (program.contains('(BSIT)')) return 'BSIT';
    if (program.contains('(BSCS)')) return 'BSCS';
    if (program.contains('(BSBA)')) return 'BSBA';
    if (program.contains('(BSA)')) return 'BSA';
    if (program.contains('(BSHM)')) return 'BSHM';
    return program;
  }
}

class _EnrollmentRequestException implements Exception {
  final int statusCode;
  final String message;

  const _EnrollmentRequestException(this.statusCode, this.message);

  @override
  String toString() => 'HTTP $statusCode: $message';
}
