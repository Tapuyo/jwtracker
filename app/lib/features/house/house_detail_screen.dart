import 'package:flutter/material.dart';

import '../../data/local/database.dart';
import '../../utils/color_utils.dart';

/// Editing a house's own fields (name/status/notes) and its household
/// members (plan Section 2.2). Visit history logging is a separate,
/// not-yet-built screen reached by tapping a household member.
class HouseDetailScreen extends StatefulWidget {
  const HouseDetailScreen({
    super.key,
    required this.database,
    required this.houseId,
  });

  final AppDatabase database;
  final String houseId;

  @override
  State<HouseDetailScreen> createState() => _HouseDetailScreenState();
}

class _HouseDetailScreenState extends State<HouseDetailScreen> {
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();

  late final Stream<List<HouseholdMember>> _membersStream = widget.database
      .watchHouseholdMembers(widget.houseId);

  MemberProfileData? _profile;
  List<Status> _statuses = const [];
  String? _selectedStatusId;
  HouseWithStatus? _initialHouse;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    final profile = await widget.database.getMemberProfile();
    final statuses = await widget.database.getActiveStatuses();
    final house = await widget.database.getHouse(widget.houseId);
    if (!mounted) return;

    setState(() {
      _profile = profile;
      _statuses = statuses;
      _initialHouse = house;
      _nameController.text = house?.house.name ?? '';
      _descriptionController.text = house?.house.description ?? '';
      _selectedStatusId =
          house?.status.id ?? (statuses.isNotEmpty ? statuses.first.id : null);
      _loading = false;
    });
  }

  Future<void> _save() async {
    final profile = _profile;
    final statusId = _selectedStatusId;
    if (profile == null || statusId == null) return;

    setState(() => _saving = true);
    await widget.database.updateHouse(
      id: widget.houseId,
      name: _nameController.text.trim().isEmpty
          ? null
          : _nameController.text.trim(),
      statusId: statusId,
      description: _descriptionController.text.trim().isEmpty
          ? null
          : _descriptionController.text.trim(),
      updatedByName: profile.fullName,
      updatedByGroup: profile.groupNumber,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Saved')));
  }

  Future<void> _addMember() async {
    final profile = _profile;
    if (profile == null) return;

    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _AddMemberDialog(),
    );
    if (name == null || name.trim().isEmpty) return;

    await widget.database.addHouseholdMember(
      houseId: widget.houseId,
      fullName: name.trim(),
      createdByName: profile.fullName,
      createdByGroup: profile.groupNumber,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_initialHouse == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('House')),
        body: const Center(child: Text('This house no longer exists.')),
      );
    }

    final house = _initialHouse!.house;

    return Scaffold(
      appBar: AppBar(
        title: const Text('House details'),
        actions: [
          IconButton(
            onPressed: _saving ? null : _save,
            tooltip: 'Save',
            icon: _saving
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _nameController,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'House name (optional)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _selectedStatusId,
            decoration: const InputDecoration(
              labelText: 'Status',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final status in _statuses)
                DropdownMenuItem(
                  value: status.id,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _StatusDot(color: hexToColor(status.color)),
                      const SizedBox(width: 8),
                      Text(status.name),
                    ],
                  ),
                ),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _selectedStatusId = value);
            },
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _descriptionController,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Notes',
              border: OutlineInputBorder(),
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                house.syncStatus == SyncStatus.synced
                    ? Icons.cloud_done_outlined
                    : Icons.cloud_upload_outlined,
                size: 16,
                color: house.syncStatus == SyncStatus.synced
                    ? Colors.green
                    : Colors.orange,
              ),
              const SizedBox(width: 4),
              Text(
                house.syncStatus == SyncStatus.synced
                    ? 'Synced'
                    : 'Pending sync',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Added by ${house.createdByName} (Group ${house.createdByGroup})',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const Divider(height: 32),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Household members',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              IconButton(
                onPressed: _addMember,
                tooltip: 'Add household member',
                icon: const Icon(Icons.person_add_alt),
              ),
            ],
          ),
          StreamBuilder<List<HouseholdMember>>(
            stream: _membersStream,
            builder: (context, snapshot) {
              final members = snapshot.data ?? const <HouseholdMember>[];
              if (members.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('No household members yet.'),
                );
              }
              return Column(
                children: [
                  for (final member in members)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.person_outline),
                      title: Text(member.fullName),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class _AddMemberDialog extends StatefulWidget {
  const _AddMemberDialog();

  @override
  State<_AddMemberDialog> createState() => _AddMemberDialogState();
}

class _AddMemberDialogState extends State<_AddMemberDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add household member'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          labelText: 'Full name',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Add'),
        ),
      ],
    );
  }
}
