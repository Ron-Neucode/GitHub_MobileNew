import 'dart:convert';

import 'package:flutter/material.dart';

import '../../services/portal_service.dart';

class InstructorInvitationScreen extends StatefulWidget {
  const InstructorInvitationScreen({super.key});

  @override
  State<InstructorInvitationScreen> createState() =>
      _InstructorInvitationScreenState();
}

class _InstructorInvitationScreenState
    extends State<InstructorInvitationScreen> {
  final _tokenController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _isLoading = false;
  bool _isValidated = false;
  bool _obscurePassword = true;
  Map<String, dynamic>? _invitation;

  @override
  void dispose() {
    _tokenController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _validateInvitation() async {
    if (_tokenController.text.trim().isEmpty) {
      _showMessage('Enter the invitation token from your email.');
      return;
    }
    setState(() => _isLoading = true);
    try {
      final invitation = await PortalService.validateInstructorInvitation(
        _tokenController.text,
      );
      if (!mounted) return;
      setState(() {
        _invitation = invitation;
        _isValidated = true;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showMessage(error.toString());
    }
  }

  Future<void> _completeSetup() async {
    final password = _passwordController.text;
    if (password.length < 12 || password.length > 128) {
      _showMessage('Password must be between 12 and 128 characters.');
      return;
    }
    if (utf8.encode(password).length > 72) {
      _showMessage('Password must not exceed 72 UTF-8 bytes.');
      return;
    }
    if (password != _confirmPasswordController.text) {
      _showMessage('Passwords do not match.');
      return;
    }

    setState(() => _isLoading = true);
    try {
      await PortalService.completeInstructorInvitation(
        invitationToken: _tokenController.text,
        password: password,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Account setup complete'),
          content: const Text(
            'Your instructor account is waiting for administrator approval. You can sign in once it has been approved.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Instructor Invitation')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Use the invitation token provided by your university to set up your instructor account.',
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _tokenController,
          enabled: !_isValidated && !_isLoading,
          decoration: const InputDecoration(
            labelText: 'Invitation token',
            border: OutlineInputBorder(),
          ),
        ),
        if (_isValidated) ...[
          const SizedBox(height: 14),
          Card(
            child: ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(_invitation?['fullName']?.toString() ?? 'Instructor'),
              subtitle: Text(_invitation?['email']?.toString() ?? ''),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            decoration: InputDecoration(
              labelText: 'Password (12–128 characters)',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(
                  _obscurePassword ? Icons.visibility : Icons.visibility_off,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _confirmPasswordController,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Confirm password',
              border: OutlineInputBorder(),
            ),
          ),
        ],
        const SizedBox(height: 18),
        FilledButton(
          onPressed: _isLoading
              ? null
              : _isValidated
              ? _completeSetup
              : _validateInvitation,
          child: _isLoading
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(_isValidated ? 'Set password' : 'Validate invitation'),
        ),
      ],
    ),
  );
}
