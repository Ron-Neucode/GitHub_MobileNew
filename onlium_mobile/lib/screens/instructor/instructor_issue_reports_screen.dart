import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/api_config.dart';
import '../../providers/auth_provider.dart';
import '../../services/data_sync_service.dart';
import '../../services/portal_service.dart';
import '../../theme/app_theme.dart';
import 'ticketdesk_sso_stub.dart'
    if (dart.library.html) 'ticketdesk_sso_web.dart'
    if (dart.library.io) 'ticketdesk_sso_mobile.dart'
    as ticketdesk_sso;

class InstructorIssueReportsScreen extends StatefulWidget {
  const InstructorIssueReportsScreen({super.key});

  @override
  State<InstructorIssueReportsScreen> createState() =>
      _InstructorIssueReportsScreenState();
}

class _InstructorIssueReportsScreenState
    extends State<InstructorIssueReportsScreen>
    with DataSyncAware<InstructorIssueReportsScreen> {
  static const _categories = [
    'Facilities',
    'Classroom Equipment',
    'Hardware',
    'Network',
    'Other',
  ];
  static const _priorities = ['Low', 'Medium', 'High', 'Urgent'];

  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _locationController = TextEditingController();
  List<Map<String, dynamic>> _tickets = [];
  List<Map<String, dynamic>> _notifications = [];
  String _category = 'Facilities';
  String _priority = 'Medium';
  String? _errorMessage;
  String? _notice;
  bool _isLoading = true;
  bool _isSubmitting = false;
  bool _isOpeningTicketDesk = false;
  bool _showResolved = false;
  bool _showNotifications = false;

  @override
  void onDataSync() {
    if (!_isLoading && !_isSubmitting) _loadData();
  }

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  Future<String?> _sessionToken() async {
    final token = context.read<AuthProvider>().token;
    if (token == null || token.isEmpty) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Your session has expired. Please sign in again.';
        });
      }
      return null;
    }
    return token;
  }

  Future<void> _loadData() async {
    final token = await _sessionToken();
    if (token == null || !mounted) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final tickets = await PortalService.getInstructorIssueTickets(token);
      final notifications = await PortalService.getInstructorIssueNotifications(
        token,
      );
      if (!mounted) return;
      setState(() {
        _tickets = tickets;
        _notifications = notifications;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _submitIssue() async {
    if (!_formKey.currentState!.validate()) return;
    final token = await _sessionToken();
    if (token == null) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _notice = null;
    });
    try {
      final created = await PortalService.createInstructorIssueTicket(
        token,
        title: _titleController.text.trim(),
        description: _descriptionController.text.trim(),
        category: _category,
        priority: _priority,
        location: _locationController.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _tickets = [created, ..._tickets];
        _titleController.clear();
        _descriptionController.clear();
        _locationController.clear();
        _category = 'Facilities';
        _priority = 'Medium';
        _notice = 'Your report was submitted as ticket #${created['id']}.';
        _isSubmitting = false;
      });
      _formKey.currentState!.reset();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.toString();
        _isSubmitting = false;
      });
    }
  }

  Future<void> _openTicketDesk() async {
    final token = await _sessionToken();
    if (token == null) return;
    setState(() {
      _isOpeningTicketDesk = true;
      _errorMessage = null;
    });
    try {
      final baseUri = ApiConfig.ticketDeskBaseUri;
      final ssoToken = await PortalService.createInstructorTicketDeskSession(
        token,
      );
      if (!mounted) return;
      await ticketdesk_sso.openTicketDeskSso(context, baseUri, ssoToken);
    } catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.toString());
    } finally {
      if (mounted) setState(() => _isOpeningTicketDesk = false);
    }
  }

  Future<void> _markNotificationRead(Map<String, dynamic> notification) async {
    if (notification['isRead'] == true) return;
    final id = notification['id']?.toString();
    if (id == null || id.isEmpty) {
      setState(() {
        _errorMessage = 'This notification has no valid identifier.';
      });
      return;
    }
    final token = await _sessionToken();
    if (token == null) return;
    try {
      await PortalService.markInstructorIssueNotificationRead(token, id);
      if (!mounted) return;
      setState(() {
        notification['isRead'] = true;
        _errorMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.toString());
    }
  }

  Future<void> _showConversation(Map<String, dynamic> ticket) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _TicketConversationDialog(ticket: ticket),
    );
  }

  @override
  Widget build(BuildContext context) {
    final unreadCount = _notifications.where((item) {
      return item['isRead'] != true;
    }).length;
    final visibleTickets = _tickets.where((ticket) {
      final status = ticket['status']?.toString().toLowerCase();
      final isResolved = status == 'resolved' || status == 'closed';
      return _showResolved ? isResolved : !isResolved;
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Report a school issue',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AppColors.deepCerulean,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Refresh reports and notifications',
              onPressed: _isLoading ? null : _loadData,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        Text(
          'Report a problem, follow its progress, and reply to the support team.',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: AppColors.mutedInk),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _isOpeningTicketDesk ? null : _openTicketDesk,
            icon: _isOpeningTicketDesk
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.open_in_new_rounded),
            label: Text(
              _isOpeningTicketDesk ? 'Opening TicketDesk…' : 'Open TicketDesk',
            ),
          ),
        ),
        if (_notice != null) ...[
          const SizedBox(height: 10),
          _message(_notice!, AppColors.teal),
        ],
        if (_errorMessage != null) ...[
          const SizedBox(height: 10),
          _message(_errorMessage!, AppColors.error),
        ],
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Submit a report',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _titleController,
                    maxLength: 200,
                    decoration: const InputDecoration(
                      labelText: 'Issue title',
                      hintText: 'e.g. Broken projector in Room 204',
                      counterText: '',
                    ),
                    validator: (value) => _validateRequired(value, 200),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _descriptionController,
                    maxLength: 5000,
                    minLines: 4,
                    maxLines: 6,
                    decoration: const InputDecoration(
                      labelText: 'Description',
                      hintText:
                          'Describe the damage or problem and when you noticed it.',
                      alignLabelWithHint: true,
                      counterText: '',
                    ),
                    validator: (value) => _validateRequired(value, 5000),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _locationController,
                    maxLength: 200,
                    decoration: const InputDecoration(
                      labelText: 'Building, room, or location',
                      hintText: 'e.g. Main Building, Room 204',
                      counterText: '',
                    ),
                    validator: (value) => _validateRequired(value, 200),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: _category,
                    decoration: const InputDecoration(labelText: 'Issue type'),
                    items: _categories
                        .map(
                          (category) => DropdownMenuItem(
                            value: category,
                            child: Text(category),
                          ),
                        )
                        .toList(),
                    onChanged: _isSubmitting
                        ? null
                        : (value) {
                            if (value != null) {
                              setState(() => _category = value);
                            }
                          },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _priority,
                    decoration: const InputDecoration(labelText: 'Priority'),
                    items: _priorities
                        .map(
                          (priority) => DropdownMenuItem(
                            value: priority,
                            child: Text(priority),
                          ),
                        )
                        .toList(),
                    onChanged: _isSubmitting
                        ? null
                        : (value) {
                            if (value != null) {
                              setState(() => _priority = value);
                            }
                          },
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Do not include student passwords or other sensitive student information in the report.',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: AppColors.mutedInk),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _isSubmitting ? null : _submitIssue,
                    icon: _isSubmitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_outlined),
                    label: Text(
                      _isSubmitting ? 'Sending report…' : 'Submit issue report',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Text(
                _showNotifications
                    ? 'TicketDesk notifications'
                    : _showResolved
                    ? 'Resolved reports'
                    : 'My reports',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            IconButton(
              tooltip: 'Reports',
              onPressed: () => setState(() {
                _showNotifications = false;
                _showResolved = false;
              }),
              icon: const Icon(Icons.confirmation_number_outlined),
            ),
            IconButton(
              tooltip: 'Resolved reports',
              onPressed: () => setState(() {
                _showNotifications = false;
                _showResolved = true;
              }),
              icon: const Icon(Icons.task_alt_rounded),
            ),
            Stack(
              alignment: Alignment.topRight,
              children: [
                IconButton(
                  tooltip: 'Notifications',
                  onPressed: () => setState(() {
                    _showNotifications = true;
                    _showResolved = false;
                  }),
                  icon: const Icon(Icons.notifications_outlined),
                ),
                if (unreadCount > 0)
                  IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.error,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        unreadCount > 99 ? '99+' : '$unreadCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
        if (!_showNotifications)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              _showResolved
                  ? 'Review completed work and resolution notes.'
                  : 'Track open and in-progress issues you reported.',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.mutedInk),
            ),
          ),
        if (_isLoading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_showNotifications)
          _notificationList()
        else if (visibleTickets.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Text(
                _showResolved
                    ? 'You have no resolved issue reports.'
                    : 'You have no active issue reports.',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: AppColors.mutedInk),
              ),
            ),
          )
        else
          ...visibleTickets.map(_ticketCard),
      ],
    );
  }

  Widget _notificationList() {
    if (_notifications.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Text(
            'You have no TicketDesk notifications.',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: AppColors.mutedInk),
          ),
        ),
      );
    }
    return Column(
      children: _notifications.map((notification) {
        final isRead = notification['isRead'] == true;
        final createdAt = _formatDate(notification['createdAt']);
        return Card(
          margin: const EdgeInsets.only(top: 8),
          child: ListTile(
            leading: Icon(
              isRead
                  ? Icons.notifications_none_rounded
                  : Icons.notifications_active_rounded,
              color: isRead ? AppColors.mutedInk : AppColors.cerulean,
            ),
            title: Text(
              notification['message']?.toString() ?? '',
              style: TextStyle(
                fontWeight: isRead ? FontWeight.normal : FontWeight.w700,
              ),
            ),
            subtitle: createdAt == null ? null : Text(createdAt),
            trailing: isRead
                ? const Icon(Icons.done_rounded)
                : TextButton(
                    onPressed: () => _markNotificationRead(notification),
                    child: const Text('Mark read'),
                  ),
          ),
        );
      }).toList(),
    );
  }

  String? _validateRequired(String? value, int maxLength) {
    if (value == null || value.trim().isEmpty) return 'This field is required.';
    if (value.trim().length > maxLength) {
      return 'Use $maxLength characters or fewer.';
    }
    return null;
  }

  Widget _message(String text, Color color) => Card(
    color: color.withValues(alpha: 0.1),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Text(text, style: TextStyle(color: color)),
    ),
  );

  String? _formatDate(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return null;
    final local = date.toLocal();
    final dateText = MaterialLocalizations.of(context).formatMediumDate(local);
    final timeText = MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(TimeOfDay.fromDateTime(local));
    return '$dateText · $timeText';
  }

  Widget _ticketCard(Map<String, dynamic> ticket) {
    final status = ticket['status']?.toString() ?? 'Unknown';
    final resolutionCause = ticket['resolutionCause']?.toString();
    final resolutionAction = ticket['resolutionAction']?.toString();
    final resolutionSuggestion = ticket['resolutionSuggestion']?.toString();
    final statusColor = switch (status.toLowerCase()) {
      'resolved' || 'closed' => AppColors.teal,
      'in progress' => AppColors.cerulean,
      _ => AppColors.amber,
    };

    return Card(
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    '#${ticket['id']} · ${ticket['title'] ?? ''}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    status,
                    style: TextStyle(
                      color: statusColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(ticket['description']?.toString() ?? ''),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                _ticketDetail(Icons.category_outlined, ticket['category']),
                _ticketDetail(
                  Icons.flag_outlined,
                  '${ticket['priority'] ?? ''} priority',
                ),
                if ((ticket['location']?.toString() ?? '').isNotEmpty)
                  _ticketDetail(Icons.place_outlined, ticket['location']),
                if (_formatDate(ticket['createdAt']) case final createdAt?)
                  _ticketDetail(Icons.schedule_rounded, createdAt),
              ],
            ),
            if (resolutionCause != null && resolutionCause.isNotEmpty)
              _resolutionLine('Update', resolutionCause),
            if (resolutionAction != null && resolutionAction.isNotEmpty)
              _resolutionLine('Action taken', resolutionAction),
            if (resolutionSuggestion != null && resolutionSuggestion.isNotEmpty)
              _resolutionLine('Suggestion', resolutionSuggestion),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => _showConversation(ticket),
                icon: const Icon(Icons.forum_outlined),
                label: const Text('View conversation'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ticketDetail(IconData icon, dynamic value) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 15, color: AppColors.mutedInk),
      const SizedBox(width: 4),
      Text(value?.toString() ?? ''),
    ],
  );

  Widget _resolutionLine(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$label: ',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          TextSpan(text: value),
        ],
      ),
    ),
  );
}

class _TicketConversationDialog extends StatefulWidget {
  const _TicketConversationDialog({required this.ticket});

  final Map<String, dynamic> ticket;

  @override
  State<_TicketConversationDialog> createState() =>
      _TicketConversationDialogState();
}

class _TicketConversationDialogState extends State<_TicketConversationDialog>
    with DataSyncAware<_TicketConversationDialog> {
  static const _suggestedReplies = [
    'Thank you for the update.',
    'Could you please provide an estimated completion time?',
    'The issue is still occurring.',
  ];

  final _replyController = TextEditingController();
  List<Map<String, dynamic>> _replies = [];
  String? _errorMessage;
  bool _isLoading = true;
  bool _isSending = false;

  String get _ticketId => widget.ticket['id'].toString();
  bool get _isClosed {
    final status = widget.ticket['status']?.toString().toLowerCase();
    return status == 'resolved' || status == 'closed';
  }

  @override
  void onDataSync() {
    if (!_isLoading && !_isSending) _loadReplies();
  }

  @override
  void initState() {
    super.initState();
    _loadReplies();
  }

  @override
  void dispose() {
    _replyController.dispose();
    super.dispose();
  }

  Future<void> _loadReplies() async {
    final token = context.read<AuthProvider>().token;
    if (token == null || token.isEmpty) {
      setState(() {
        _errorMessage = 'Your session has expired. Please sign in again.';
        _isLoading = false;
      });
      return;
    }
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final replies = await PortalService.getInstructorIssueReplies(
        token,
        _ticketId,
      );
      if (!mounted) return;
      setState(() {
        _replies = replies;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _sendReply() async {
    final message = _replyController.text.trim();
    if (message.isEmpty || message.length > 5000 || _isSending || _isClosed) {
      return;
    }
    final token = context.read<AuthProvider>().token;
    if (token == null || token.isEmpty) {
      setState(() {
        _errorMessage = 'Your session has expired. Please sign in again.';
      });
      return;
    }

    setState(() {
      _isSending = true;
      _errorMessage = null;
    });
    try {
      final created = await PortalService.createInstructorIssueReply(
        token,
        _ticketId,
        message: message,
      );
      if (!mounted) return;
      setState(() {
        _replies = [..._replies, created];
        _replyController.clear();
        _isSending = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.toString();
        _isSending = false;
      });
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.enter &&
        (HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed)) {
      unawaited(_sendReply());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final contentHeight = (media.size.height - media.viewInsets.bottom - 240)
        .clamp(180.0, 520.0)
        .toDouble();

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      title: Text('Ticket #$_ticketId conversation'),
      content: SizedBox(
        width: 520,
        height: contentHeight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${_replies.length} ${_replies.length == 1 ? 'reply' : 'replies'}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _errorMessage != null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _errorMessage!,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.error),
                          ),
                          TextButton.icon(
                            onPressed: _loadReplies,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Try again'),
                          ),
                        ],
                      ),
                    )
                  : _replies.isEmpty
                  ? Center(
                      child: Text(
                        'No replies yet.',
                        style: TextStyle(color: AppColors.mutedInk),
                      ),
                    )
                  : ListView.separated(
                      itemCount: _replies.length,
                      separatorBuilder: (_, _) => const Divider(height: 16),
                      itemBuilder: (context, index) {
                        final reply = _replies[index];
                        final createdAt = DateTime.tryParse(
                          reply['createdAt']?.toString() ?? '',
                        );
                        final isInstructor =
                            reply['authorRole']?.toString().toLowerCase() ==
                            'user';
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    reply['authorName']?.toString() ??
                                        (isInstructor ? 'You' : 'Support team'),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (createdAt != null)
                                  Text(
                                    _formatReplyDate(createdAt),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(reply['message']?.toString() ?? ''),
                          ],
                        );
                      },
                    ),
            ),
            if (_isClosed) ...[
              const SizedBox(height: 8),
              const Text(
                'This report is resolved or closed, so replies are disabled.',
              ),
            ] else ...[
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _suggestedReplies
                      .map(
                        (suggestion) => Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ActionChip(
                            label: Text(suggestion),
                            onPressed: _isSending
                                ? null
                                : () {
                                    _replyController.text = suggestion;
                                    _replyController.selection =
                                        TextSelection.collapsed(
                                          offset: suggestion.length,
                                        );
                                    setState(() {});
                                  },
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
              const SizedBox(height: 4),
              Focus(
                onKeyEvent: _handleKeyEvent,
                child: TextField(
                  controller: _replyController,
                  maxLength: 5000,
                  minLines: 1,
                  maxLines: 3,
                  enabled: !_isSending,
                  decoration: const InputDecoration(
                    labelText: 'Write a reply',
                    hintText: 'Ctrl+Enter or Cmd+Enter to send',
                    alignLabelWithHint: true,
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: _isSending ? null : _sendReply,
                  icon: _isSending
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded),
                  label: const Text('Send reply'),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isLoading ? null : _loadReplies,
          child: const Text('Refresh'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  String _formatReplyDate(DateTime date) {
    final local = date.toLocal();
    final dateText = MaterialLocalizations.of(context).formatMediumDate(local);
    final timeText = MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(TimeOfDay.fromDateTime(local));
    return '$dateText · $timeText';
  }
}
