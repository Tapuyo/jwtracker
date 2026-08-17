import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../config/supabase_config.dart';
import '../../data/local/database.dart';
import '../../data/remote/sync_service.dart';
import '../../utils/color_utils.dart';
import '../house/house_detail_screen.dart';

/// Fallback camera position used until we know the user's location or
/// there's at least one house to frame — the middle of the ocean is a
/// deliberately obvious "no data yet" state rather than a misleading city.
const _fallbackCenter = LatLng(0, 0);
const _fallbackZoom = 2.0;

class MapScreen extends StatefulWidget {
  const MapScreen({super.key, required this.database});

  final AppDatabase database;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final _mapController = MapController();
  MemberProfileData? _profile;
  bool _locating = false;
  // The spot the user just tapped, awaiting confirmation via the "Add house"
  // button — tapping the map only stages a point, it never creates a house
  // by itself.
  LatLng? _pendingPoint;
  // Created once: calling watchHouses() from build() would open a fresh
  // stream (and tear down the old one) on every rebuild, e.g. every time
  // _pendingPoint changes.
  late final Stream<List<HouseWithStatus>> _housesStream =
      widget.database.watchHouses();
  late final _syncService = SyncService(widget.database);
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _loadProfile();
    _centerOnCurrentLocation(showErrors: false);
    // Best-effort: get the latest shared list on open without bothering the
    // user if they're offline right now — the manual button surfaces errors.
    _sync(showErrors: false);
  }

  Future<void> _loadProfile() async {
    final profile = await widget.database.getMemberProfile();
    if (mounted) setState(() => _profile = profile);
  }

  Future<void> _sync({required bool showErrors}) async {
    if (!SupabaseConfig.isConfigured) {
      if (showErrors) {
        _showMessage(
          'Supabase isn\'t configured yet — see lib/config/supabase_config.dart.',
        );
      }
      return;
    }
    if (_syncing) return;

    setState(() => _syncing = true);
    try {
      await _syncService.sync();
      if (showErrors) _showMessage('Synced with server.');
    } catch (e) {
      if (showErrors) _showMessage('Sync failed: $e');
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  // Wrapped in a single try/catch because every call here crosses a platform
  // channel: a native-side failure (or, as in tests, no plugin registered at
  // all) must not crash the unawaited initState call that kicks this off.
  Future<Position?> _determinePosition({required bool showErrors}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (showErrors) _showMessage('Location services are disabled.');
        return null;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied) {
        if (showErrors) _showMessage('Location permission denied.');
        return null;
      }
      if (permission == LocationPermission.deniedForever) {
        if (showErrors) {
          _showMessage(
            'Location permission is permanently denied. '
            'Enable it from system settings to use GPS placement.',
          );
        }
        return null;
      }

      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
    } catch (_) {
      if (showErrors) _showMessage('Could not determine your location.');
      return null;
    }
  }

  Future<void> _centerOnCurrentLocation({required bool showErrors}) async {
    setState(() => _locating = true);
    final position = await _determinePosition(showErrors: showErrors);
    if (position != null && mounted) {
      _mapController.move(
        LatLng(position.latitude, position.longitude),
        16,
      );
    }
    if (mounted) setState(() => _locating = false);
  }

  Future<void> _confirmAddHouseAtPendingPoint() async {
    final point = _pendingPoint;
    if (point == null) return;

    final profile = _profile;
    if (profile == null) {
      _showMessage('Set up your profile before adding houses.');
      return;
    }

    final statuses = await widget.database.getActiveStatuses();
    if (statuses.isEmpty) {
      _showMessage('No house statuses are configured yet.');
      return;
    }
    if (!mounted) return;

    final details = await showDialog<_NewHouseDetails>(
      context: context,
      builder: (_) => _AddHouseDialog(statuses: statuses),
    );

    // Whether they confirmed or cancelled, the staged point is spent —
    // tapping the map again starts a fresh selection.
    if (mounted) setState(() => _pendingPoint = null);
    if (details == null) return;

    await widget.database.addHouse(
      latitude: point.latitude,
      longitude: point.longitude,
      name: details.name,
      statusId: details.statusId,
      createdByName: profile.fullName,
      createdByGroup: profile.groupNumber,
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _openHouseDetails(HouseWithStatus entry) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => HouseDetailScreen(
          database: widget.database,
          houseId: entry.house.id,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Houses'),
        actions: [
          IconButton(
            onPressed: _syncing ? null : () => _sync(showErrors: true),
            tooltip: 'Sync with server',
            icon: _syncing
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync),
          ),
        ],
      ),
      body: StreamBuilder<List<HouseWithStatus>>(
        stream: _housesStream,
        builder: (context, snapshot) {
          final houses = snapshot.data ?? const <HouseWithStatus>[];
          return FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _fallbackCenter,
              initialZoom: _fallbackZoom,
              onTap: (_, point) => setState(() => _pendingPoint = point),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.jwtracking.jwtracking',
              ),
              MarkerLayer(
                markers: [
                  for (final entry in houses)
                    Marker(
                      point: LatLng(entry.house.latitude, entry.house.longitude),
                      width: 36,
                      height: 36,
                      child: GestureDetector(
                        onTap: () => _openHouseDetails(entry),
                        child: _HouseMarker(entry: entry),
                      ),
                    ),
                  if (_pendingPoint != null)
                    Marker(
                      point: _pendingPoint!,
                      width: 36,
                      height: 36,
                      child: const IgnorePointer(
                        child: Icon(
                          Icons.add_location_alt,
                          color: Colors.black87,
                          size: 36,
                        ),
                      ),
                    ),
                ],
              ),
              const RichAttributionWidget(
                attributions: [
                  TextSourceAttribution('OpenStreetMap contributors'),
                ],
              ),
            ],
          );
        },
      ),
      floatingActionButton: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          FloatingActionButton(
            heroTag: 'locate-me',
            mini: true,
            onPressed: _locating
                ? null
                : () => _centerOnCurrentLocation(showErrors: true),
            child: _locating
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.my_location),
          ),
          if (_pendingPoint != null) ...[
            const SizedBox(height: 12),
            FloatingActionButton.extended(
              heroTag: 'add-house',
              onPressed: _confirmAddHouseAtPendingPoint,
              icon: const Icon(Icons.add_location_alt),
              label: const Text('Add house'),
            ),
          ],
        ],
      ),
    );
  }
}

class _HouseMarker extends StatelessWidget {
  const _HouseMarker({required this.entry});

  final HouseWithStatus entry;

  @override
  Widget build(BuildContext context) {
    final color = hexToColor(entry.status.color);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(Icons.location_on, color: color, size: 36),
        if (entry.house.syncStatus != SyncStatus.synced)
          const Positioned(
            right: 2,
            top: 0,
            child: Icon(Icons.cloud_upload, size: 12, color: Colors.orange),
          ),
      ],
    );
  }
}

class _NewHouseDetails {
  const _NewHouseDetails({required this.name, required this.statusId});

  final String? name;
  final String statusId;
}

class _AddHouseDialog extends StatefulWidget {
  const _AddHouseDialog({required this.statuses});

  final List<Status> statuses;

  @override
  State<_AddHouseDialog> createState() => _AddHouseDialogState();
}

class _AddHouseDialogState extends State<_AddHouseDialog> {
  final _nameController = TextEditingController();
  late String _selectedStatusId = widget.statuses.first.id;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New house'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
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
              for (final status in widget.statuses)
                DropdownMenuItem(value: status.id, child: Text(status.name)),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _selectedStatusId = value);
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            _NewHouseDetails(
              name: _nameController.text.trim().isEmpty
                  ? null
                  : _nameController.text.trim(),
              statusId: _selectedStatusId,
            ),
          ),
          child: const Text('Add'),
        ),
      ],
    );
  }
}
