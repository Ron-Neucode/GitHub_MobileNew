import 'package:flutter/material.dart';

import '../classes/student_class_screen.dart';
import '../resources/resource_screen.dart';

class LearningHubScreen extends StatelessWidget {
  const LearningHubScreen({super.key, this.isActive = true});

  final bool isActive;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 4,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Learning'),
        bottom: const TabBar(
          tabs: [
            Tab(
              icon: Icon(Icons.campaign_outlined),
              text: 'Class Announcement',
            ),
            Tab(icon: Icon(Icons.folder_outlined), text: 'Class Materials'),
            Tab(icon: Icon(Icons.calendar_month_outlined), text: 'Calendar'),
            Tab(icon: Icon(Icons.article_outlined), text: 'Resources'),
          ],
        ),
      ),
      body: TabBarView(
        children: [
          StudentClassScreen(
            showAppBar: false,
            content: StudentClassContent.announcements,
            isActive: isActive,
          ),
          StudentClassScreen(
            showAppBar: false,
            content: StudentClassContent.materials,
            isActive: isActive,
          ),
          StudentClassScreen(
            showAppBar: false,
            content: StudentClassContent.calendar,
            isActive: isActive,
          ),
          ResourceScreen(showAppBar: false, isActive: isActive),
        ],
      ),
    ),
  );
}
