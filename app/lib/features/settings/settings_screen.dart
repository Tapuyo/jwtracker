import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../config/supabase_config.dart';
import '../../data/local/database.dart';
import '../../data/remote/auth_service.dart';
import '../../data/remote/sync_service.dart';
import '../../data/roles.dart';
import '../../theme/app_theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.database});

  final AppDatabase database;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final _syncService = SyncService(widget.database);
  final _authService = AuthService();
  late final _profileStream = widget.database.watchMemberProfile();
  bool _syncing = false;

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _sync() async {
    if (!SupabaseConfig.isConfigured) {
      _showMessage(
        'Supabase isn\'t configured yet — see lib/config/supabase_config.dart.',
      );
      return;
    }
    setState(() => _syncing = true);
    try {
      await _syncService.sync();
      _showMessage('Synced with server.');
    } catch (e) {
      _showMessage('Sync failed: $e');
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _editProfile(MemberProfileData profile) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (_) => _EditProfileDialog(
        database: widget.database,
        profile: profile,
      ),
    );
    if (result == true) _showMessage('Profile updated.');
  }

  Future<void> _signOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'Your local ministry data stays on this device. Signing back in '
          'as the same account will pick up right where you left off.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _authService.signOut();
    // AuthGate is listening to the auth state stream and swaps to the
    // sign-in screen on its own.
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: StreamBuilder<MemberProfileData?>(
        stream: _profileStream,
        builder: (context, snapshot) {
          final profile = snapshot.data;
          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              const _SectionHeader('Profile'),
              Card(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                child: ListTile(
                  leading: _ProfileAvatar(profile: profile, radius: 20),
                  title: Text(profile?.fullName ?? '—'),
                  subtitle: Text(
                    profile == null
                        ? 'No profile loaded'
                        : [
                            'Group ${profile.groupNumber}',
                            if (profile.role != null) profile.role!,
                          ].join(' · '),
                  ),
                  trailing: profile == null
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.edit_outlined),
                          tooltip: 'Edit profile',
                          onPressed: () => _editProfile(profile),
                        ),
                ),
              ),
              const _SectionHeader('Sync'),
              Card(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      leading: _IconBadge(
                        icon: SupabaseConfig.isConfigured
                            ? Icons.cloud_done_outlined
                            : Icons.cloud_off_outlined,
                      ),
                      title: Text(
                        SupabaseConfig.isConfigured
                            ? 'Connected to Supabase'
                            : 'Supabase not configured',
                      ),
                    ),
                    const Divider(height: 1, indent: 16, endIndent: 16),
                    ListTile(
                      leading: _syncing
                          ? const Padding(
                              padding: EdgeInsets.all(8),
                              child: SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            )
                          : const _IconBadge(icon: Icons.sync),
                      title: const Text('Sync now'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _syncing ? null : _sync,
                    ),
                  ],
                ),
              ),
              const _SectionHeader('Account'),
              Card(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                child: ListTile(
                  leading: const _IconBadge(icon: Icons.logout),
                  title: const Text('Sign out'),
                  onTap: _signOut,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({required this.profile, this.radius = 24});

  final MemberProfileData? profile;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final avatarPath = profile?.avatarPath;
    final avatarUrl = profile?.avatarRemoteUrl;
    ImageProvider? image;
    if (avatarPath != null) {
      image = FileImage(File(avatarPath));
    } else if (avatarUrl != null) {
      image = NetworkImage(avatarUrl);
    }

    return CircleAvatar(
      radius: radius,
      backgroundImage: image,
      child: image == null ? const Icon(Icons.person_outline) : null,
    );
  }
}

class _EditProfileDialog extends StatefulWidget {
  const _EditProfileDialog({required this.database, required this.profile});

  final AppDatabase database;
  final MemberProfileData profile;

  @override
  State<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends State<_EditProfileDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(
    text: widget.profile.fullName,
  );
  late final _groupController = TextEditingController(
    text: widget.profile.groupNumber,
  );
  late final _phoneController = TextEditingController(
    text: widget.profile.phone ?? '',
  );
  late String? _role = widget.profile.role;
  late String? _avatarPath = widget.profile.avatarPath;
  bool _saving = false;

  @override
  void dispose() {
    _nameController.dispose();
    _groupController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      imageQuality: 85,
    );
    if (picked == null) return;

    final docsDir = await getApplicationDocumentsDirectory();
    final ext = p.extension(picked.path);
    final destination = p.join(
      docsDir.path,
      'avatar_${DateTime.now().millisecondsSinceEpoch}$ext',
    );
    await File(picked.path).copy(destination);
    if (mounted) setState(() => _avatarPath = destination);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _saving = true);
    await widget.database.updateLocalProfile(
      fullName: _nameController.text.trim(),
      groupNumber: _groupController.text.trim(),
      role: _role,
      phone: _phoneController.text.trim().isEmpty
          ? null
          : _phoneController.text.trim(),
    );
    // Changing the picture invalidates the last uploaded URL, so sync
    // knows to re-upload it — see SyncService._pushProfile.
    if (_avatarPath != widget.profile.avatarPath) {
      await widget.database.updateLocalAvatar(avatarPath: _avatarPath);
    }

    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit profile'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: GestureDetector(
                  onTap: _pickAvatar,
                  child: Stack(
                    children: [
                      CircleAvatar(
                        radius: 36,
                        backgroundImage: _avatarPath == null
                            ? null
                            : FileImage(File(_avatarPath!)),
                        child: _avatarPath == null
                            ? const Icon(Icons.person, size: 32)
                            : null,
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: CircleAvatar(
                          radius: 13,
                          backgroundColor: Theme.of(
                            context,
                          ).colorScheme.primary,
                          child: const Icon(
                            Icons.edit,
                            size: 14,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Full name',
                  border: OutlineInputBorder(),
                ),
                validator: (value) => (value == null || value.trim().isEmpty)
                    ? 'Enter your full name'
                    : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _groupController,
                decoration: const InputDecoration(
                  labelText: 'Group number',
                  border: OutlineInputBorder(),
                ),
                validator: (value) => (value == null || value.trim().isEmpty)
                    ? 'Enter your group number'
                    : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Phone (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _role,
                decoration: const InputDecoration(
                  labelText: 'Role (optional)',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final role in kMemberRoles)
                    DropdownMenuItem(value: role, child: Text(role)),
                ],
                onChanged: (value) => setState(() => _role = value),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save'),
        ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        label.toUpperCase(),
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: Colors.grey.shade600,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: AppTheme.primaryBlue.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 20, color: AppTheme.primaryBlue),
    );
  }
}
