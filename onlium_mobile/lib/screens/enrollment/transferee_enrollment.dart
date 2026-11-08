import 'package:flutter/material.dart';
import 'enrollment_screen.dart';

class TransfereeEnrollment extends StatelessWidget {
  final Map<String, dynamic>? existingDraft;

  const TransfereeEnrollment({super.key, this.existingDraft});

  @override
  Widget build(BuildContext context) {
    return BaseEnrollmentScreen(
      existingDraft: existingDraft,
      studentType: EnrollmentStudentType.transferee,
      requiredDocuments: ['Transcript of Records (TOR)', 'Honorable Dismissal'],
    );
  }
}
