import 'dart:io';

import 'package:flutter/material.dart';

import '../../data/local/database.dart';
import '../../theme/app_theme.dart';
import '../../utils/color_utils.dart';

/// Landing tab: a quick summary of local activity plus shortcuts into the
/// other tabs, so opening the app doesn't drop straight into the map.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.database,
    required this.onNavigate,
  });

  final AppDatabase database;
  final void Function(int tabIndex) onNavigate;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final _housesStream = widget.database.watchHouses();
  late final _profileStream = widget.database.watchMemberProfile();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Home')),
      body: StreamBuilder<List<HouseWithStatus>>(
        stream: _housesStream,
        builder: (context, snapshot) {
          final houses = snapshot.data ?? const <HouseWithStatus>[];
          final synced = houses
              .where((h) => h.house.syncStatus == SyncStatus.synced)
              .length;
          final syncFraction = houses.isEmpty ? 1.0 : synced / houses.length;

          final byStatus = <Status, int>{};
          for (final entry in houses) {
            byStatus.update(
              entry.status,
              (count) => count + 1,
              ifAbsent: () => 1,
            );
          }
          final topStatuses = byStatus.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              StreamBuilder<MemberProfileData?>(
                stream: _profileStream,
                builder: (context, profileSnapshot) {
                  return _WelcomeHeader(profile: profileSnapshot.data);
                },
              ),
              const SizedBox(height: 16),
              _SyncProgressCard(
                synced: synced,
                total: houses.length,
                fraction: syncFraction,
              ),
              if (topStatuses.isNotEmpty) ...[
                const SizedBox(height: 16),
                SizedBox(
                  height: 92,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: topStatuses.take(4).length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (context, index) {
                      final entry = topStatuses[index];
                      return _StatusChip(status: entry.key, count: entry.value);
                    },
                  ),
                ),
              ],
              const SizedBox(height: 24),
              Text(
                'Shortcuts',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ShortcutTile(
                      icon: Icons.map_outlined,
                      label: 'Open house map',
                      onTap: () => widget.onNavigate(1),
                    ),
                    const Divider(height: 1),
                    _ShortcutTile(
                      icon: Icons.bar_chart_outlined,
                      label: 'View reports',
                      onTap: () => widget.onNavigate(2),
                    ),
                    const Divider(height: 1),
                    _ShortcutTile(
                      icon: Icons.settings_outlined,
                      label: 'Settings',
                      onTap: () => widget.onNavigate(3),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _WelcomeHeader extends StatelessWidget {
  const _WelcomeHeader({required this.profile});

  final MemberProfileData? profile;

  @override
  Widget build(BuildContext context) {
    final avatarPath = profile?.avatarPath;
    final avatarUrl = profile?.avatarRemoteUrl;
    ImageProvider? avatarImage;
    if (avatarPath != null) {
      avatarImage = FileImage(File(avatarPath));
    } else if (avatarUrl != null) {
      avatarImage = NetworkImage(avatarUrl);
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.primaryBlue,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: Colors.white.withValues(alpha: 0.15),
            backgroundImage: avatarImage,
            child: avatarImage != null
                ? null
                : Text(
                    (profile?.fullName.isNotEmpty ?? false)
                        ? profile!.fullName[0].toUpperCase()
                        : '?',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 20,
                    ),
                  ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  profile == null ? 'Welcome' : profile!.fullName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                if (profile != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Group ${profile!.groupNumber}',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.85),
                      fontSize: 13,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SyncProgressCard extends StatelessWidget {
  const _SyncProgressCard({
    required this.synced,
    required this.total,
    required this.fraction,
  });

  final int synced;
  final int total;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Sync status',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Icon(
                  Icons.cloud_done_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: fraction,
                minHeight: 8,
                backgroundColor: Colors.grey.shade200,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              total == 0
                  ? 'No houses recorded yet'
                  : '$synced / $total houses synced',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status, required this.count});

  final Status status;
  final int count;

  @override
  Widget build(BuildContext context) {
    final color = hexToColor(status.color);
    return Container(
      width: 120,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          CircleAvatar(radius: 5, backgroundColor: color),
          Text(
            '$count',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            status.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _ShortcutTile extends StatelessWidget {
  const _ShortcutTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon),
      title: Text(label),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}
