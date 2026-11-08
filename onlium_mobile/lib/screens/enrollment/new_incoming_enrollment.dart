import 'package:flutter/material.dart';
import 'enrollment_screen.dart';

class NewIncomingEnrollment extends StatelessWidget {
  final Map<String, dynamic>? existingDraft;

  const NewIncomingEnrollment({super.key, this.existingDraft});

  @override
  Widget build(BuildContext context) {
    return BaseEnrollmentScreen(
      existingDraft: existingDraft,
      studentType: EnrollmentStudentType.newIncoming,
      requiredDocuments: [
        'Report Card',
        'Good Moral Certificate',
        'PSA Birth Certificate',
      ],
    );
  }
}
