import 'package:flutter/material.dart';

import '../../data/local/database.dart';
import '../../utils/color_utils.dart';

/// Tallies the locally known houses by status — a lightweight report, not a
/// synced/server-side one, since it's just grouping the same stream the map
/// already watches.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, required this.database});

  final AppDatabase database;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  late final _housesStream = widget.database.watchHouses();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reports')),
      body: StreamBuilder<List<HouseWithStatus>>(
        stream: _housesStream,
        builder: (context, snapshot) {
          final houses = snapshot.data ?? const <HouseWithStatus>[];
          if (houses.isEmpty) {
            return const Center(child: Text('No houses recorded yet.'));
          }

          final byStatus = <Status, List<HouseWithStatus>>{};
          for (final entry in houses) {
            byStatus.putIfAbsent(entry.status, () => []).add(entry);
          }
          final statuses = byStatus.keys.toList()
            ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
          final pending = houses
              .where((h) => h.house.syncStatus != SyncStatus.synced)
              .length;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: _SummaryTile(
                      label: 'Total houses',
                      value: '${houses.length}',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _SummaryTile(
                      label: 'Statuses used',
                      value: '${statuses.length}',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _SummaryTile(label: 'Pending sync', value: '$pending'),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Text(
                'By status',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final status in statuses)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: _StatusBar(
                            status: status,
                            count: byStatus[status]!.length,
                            total: houses.length,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SummaryTile extends StatelessWidget {
  const _SummaryTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 2,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({
    required this.status,
    required this.count,
    required this.total,
  });

  final Status status;
  final int count;
  final int total;

  @override
  Widget build(BuildContext context) {
    final color = hexToColor(status.color);
    final fraction = total == 0 ? 0.0 : count / total;
    final percent = (fraction * 100).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CircleAvatar(radius: 5, backgroundColor: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                status.name,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            Text(
              '$count ($percent%)',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 6,
            backgroundColor: Colors.grey.shade200,
            valueColor: AlwaysStoppedAnimation(color),
          ),
        ),
      ],
    );
  }
}
