import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'tables.dart';

export 'tables.dart' show SyncStatus;

part 'database.g.dart';

@DriftDatabase(
  tables: [
    MemberProfile,
    SyncMeta,
    ConflictLog,
    Statuses,
    Labels,
    Houses,
    HouseLabels,
    HouseholdMembers,
    Visits,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  @visibleForTesting
  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await _seedDefaultStatuses();
        },
        onUpgrade: (m, from, to) async {
          // v2: member_profile gains auth-backed fields (see
          // database/SCHEMA.md "Authentication & profiles"). Existing local
          // profiles (created before login existed) are left with these
          // columns null; the app re-collects them via sign-in/sign-up.
          if (from < 2) {
            await m.addColumn(memberProfile, memberProfile.authUserId);
            await m.addColumn(memberProfile, memberProfile.email);
            await m.addColumn(memberProfile, memberProfile.phone);
            await m.addColumn(memberProfile, memberProfile.role);
            await m.addColumn(memberProfile, memberProfile.avatarPath);
            await m.addColumn(memberProfile, memberProfile.avatarRemoteUrl);
          }
        },
      );

  // Matches the seed data in database/supabase_schema.sql — including the
  // ids. A device seeds these locally before it's ever synced, so if the
  // ids didn't match the server's copy, a pushed house's status_id would
  // fail Supabase's foreign key (no row with that id server-side), and
  // pulling statuses would create duplicates instead of updating this seed.
  Future<void> _seedDefaultStatuses() async {
    const defaults = <(String id, String name, String color, int sortOrder)>[
      ('11111111-1111-1111-1111-111111111101', 'Not Visited', '#9E9E9E', 0),
      ('11111111-1111-1111-1111-111111111102', 'Visited', '#42A5F5', 1),
      ('11111111-1111-1111-1111-111111111103', 'Interested', '#66BB6A', 2),
      (
        '11111111-1111-1111-1111-111111111104',
        'Follow-up Needed',
        '#FFA726',
        3,
      ),
      (
        '11111111-1111-1111-1111-111111111105',
        'Regular Attendee',
        '#AB47BC',
        4,
      ),
      ('11111111-1111-1111-1111-111111111106', 'Do Not Visit', '#E53935', 5),
    ];
    for (final (id, name, color, sortOrder) in defaults) {
      await into(statuses).insert(
        StatusesCompanion.insert(
          id: Value(id),
          name: name,
          color: color,
          sortOrder: Value(sortOrder),
        ),
      );
    }
  }

  Future<MemberProfileData?> getMemberProfile() {
    return (select(memberProfile)..where((p) => p.id.equals(1)))
        .getSingleOrNull();
  }

  Stream<MemberProfileData?> watchMemberProfile() {
    return (select(memberProfile)..where((p) => p.id.equals(1)))
        .watchSingleOrNull();
  }

  /// Writes the local profile row right after sign up/in — either freshly
  /// entered on this device (sign up) or pulled from the `profiles` table
  /// (sign in on a device that's never seen this account before).
  Future<void> saveLocalProfile({
    required String authUserId,
    required String email,
    String? phone,
    required String fullName,
    required String groupNumber,
    String? role,
    String? avatarPath,
    String? avatarRemoteUrl,
  }) {
    return into(memberProfile).insertOnConflictUpdate(
      MemberProfileCompanion.insert(
        id: const Value(1),
        authUserId: Value(authUserId),
        email: Value(email),
        phone: Value(phone),
        fullName: fullName,
        groupNumber: groupNumber,
        role: Value(role),
        avatarPath: Value(avatarPath),
        avatarRemoteUrl: Value(avatarRemoteUrl),
        createdAt: DateTime.now(),
      ),
    );
  }

  /// Settings-screen edits to an already-signed-in profile — never touches
  /// the auth identity fields.
  Future<void> updateLocalProfile({
    required String fullName,
    required String groupNumber,
    String? role,
    String? phone,
  }) {
    return (update(memberProfile)..where((p) => p.id.equals(1))).write(
      MemberProfileCompanion(
        fullName: Value(fullName),
        groupNumber: Value(groupNumber),
        role: Value(role),
        phone: Value(phone),
      ),
    );
  }

  Future<void> updateLocalAvatar({
    String? avatarPath,
    String? avatarRemoteUrl,
  }) {
    return (update(memberProfile)..where((p) => p.id.equals(1))).write(
      MemberProfileCompanion(
        avatarPath: Value(avatarPath),
        avatarRemoteUrl: Value(avatarRemoteUrl),
      ),
    );
  }

  /// Pulls the server's copy of a profile down — used when signing in on a
  /// device that doesn't already have this account's local row.
  Future<void> upsertProfileFromRemote(
    Map<String, dynamic> row, {
    required String authUserId,
    required String email,
  }) {
    return into(memberProfile).insertOnConflictUpdate(
      MemberProfileCompanion(
        id: const Value(1),
        authUserId: Value(authUserId),
        email: Value(email),
        fullName: Value(row['full_name'] as String),
        groupNumber: Value(row['group_number'] as String),
        role: Value(row['role'] as String?),
        avatarRemoteUrl: Value(row['avatar_url'] as String?),
        createdAt: Value(DateTime.now()),
      ),
    );
  }

  Future<List<Status>> getActiveStatuses() {
    return (select(statuses)
          ..where((s) => s.isActive.equals(true))
          ..orderBy([(s) => OrderingTerm.asc(s.sortOrder)]))
        .get();
  }

  Stream<List<Status>> watchStatuses() {
    return (select(statuses)
          ..where((s) => s.isActive.equals(true))
          ..orderBy([(s) => OrderingTerm.asc(s.sortOrder)]))
        .watch();
  }

  /// Every non-deleted house, joined with its status, for the map layer.
  Stream<List<HouseWithStatus>> watchHouses() {
    final query = select(houses).join([
      innerJoin(statuses, statuses.id.equalsExp(houses.statusId)),
    ])
      ..where(houses.isDeleted.equals(false));

    return query.watch().map(
          (rows) => rows
              .map(
                (row) => HouseWithStatus(
                  house: row.readTable(houses),
                  status: row.readTable(statuses),
                ),
              )
              .toList(),
        );
  }

  Future<House> addHouse({
    required double latitude,
    required double longitude,
    String? name,
    required String statusId,
    required String createdByName,
    required String createdByGroup,
  }) {
    final now = DateTime.now();
    return into(houses).insertReturning(
      HousesCompanion.insert(
        latitude: latitude,
        longitude: longitude,
        name: Value(name),
        statusId: statusId,
        createdByName: createdByName,
        createdByGroup: createdByGroup,
        createdAt: now,
        updatedByName: createdByName,
        updatedByGroup: createdByGroup,
        updatedAt: now,
      ),
    );
  }

  /// One-time fetch (not a live stream) used to seed the edit form on the
  /// house detail screen — the form owns its own state once loaded, so it
  /// shouldn't be overwritten by a stream re-emitting mid-edit.
  Future<HouseWithStatus?> getHouse(String id) async {
    final query = select(houses).join([
      innerJoin(statuses, statuses.id.equalsExp(houses.statusId)),
    ])..where(houses.id.equals(id) & houses.isDeleted.equals(false));

    final rows = await query.get();
    if (rows.isEmpty) return null;
    final row = rows.single;
    return HouseWithStatus(
      house: row.readTable(houses),
      status: row.readTable(statuses),
    );
  }

  Future<void> updateHouse({
    required String id,
    String? name,
    required String statusId,
    String? description,
    required String updatedByName,
    required String updatedByGroup,
  }) {
    return (update(houses)..where((h) => h.id.equals(id))).write(
      HousesCompanion(
        name: Value(name),
        statusId: Value(statusId),
        description: Value(description),
        updatedByName: Value(updatedByName),
        updatedByGroup: Value(updatedByGroup),
        updatedAt: Value(DateTime.now()),
        dirty: const Value(true),
        syncStatus: const Value(SyncStatus.pending),
      ),
    );
  }

  Stream<List<HouseholdMember>> watchHouseholdMembers(String houseId) {
    return (select(householdMembers)
          ..where((m) => m.houseId.equals(houseId) & m.isDeleted.equals(false))
          ..orderBy([(m) => OrderingTerm.asc(m.fullName)]))
        .watch();
  }

  Future<void> addHouseholdMember({
    required String houseId,
    required String fullName,
    required String createdByName,
    required String createdByGroup,
  }) {
    final now = DateTime.now();
    return into(householdMembers).insert(
      HouseholdMembersCompanion.insert(
        houseId: houseId,
        fullName: fullName,
        createdByName: createdByName,
        createdByGroup: createdByGroup,
        createdAt: now,
        updatedByName: createdByName,
        updatedByGroup: createdByGroup,
        updatedAt: now,
      ),
    );
  }

  // ============================================================
  // Sync support (used by SyncService — see data/remote/sync_service.dart)
  // ============================================================

  Future<List<House>> getDirtyHouses() {
    return (select(houses)..where((h) => h.dirty.equals(true))).get();
  }

  /// Called after a house has been successfully pushed. `serverUpdatedAt`
  /// is the value Postgres actually stamped (its trigger overwrites
  /// whatever `updated_at` the client sent — see supabase_schema.sql), so
  /// local state is set to match exactly what the server now holds.
  Future<void> markHouseSynced(String id, DateTime serverUpdatedAt) {
    return (update(houses)..where((h) => h.id.equals(id))).write(
      HousesCompanion(
        dirty: const Value(false),
        syncStatus: const Value(SyncStatus.synced),
        serverUpdatedAt: Value(serverUpdatedAt),
        updatedAt: Value(serverUpdatedAt),
      ),
    );
  }

  /// Upserts a house row pulled from Supabase. If the local row has unsynced
  /// edits (`dirty`), the pull leaves it alone rather than overwriting them
  /// — those edits are what the preceding push in SyncService.sync() was
  /// for; if the push failed, this pull shouldn't silently discard them.
  Future<void> upsertHouseFromRemote(Map<String, dynamic> row) async {
    final id = row['id'] as String;
    final existing = await (select(
      houses,
    )..where((h) => h.id.equals(id))).getSingleOrNull();
    if (existing != null && existing.dirty) return;

    final updatedAt = DateTime.parse(row['updated_at'] as String);
    await into(houses).insertOnConflictUpdate(
      HousesCompanion(
        id: Value(id),
        latitude: Value((row['latitude'] as num).toDouble()),
        longitude: Value((row['longitude'] as num).toDouble()),
        name: Value(row['name'] as String?),
        statusId: Value(row['status_id'] as String),
        description: Value(row['description'] as String?),
        createdByName: Value(row['created_by_name'] as String),
        createdByGroup: Value(row['created_by_group'] as String),
        createdAt: Value(DateTime.parse(row['created_at'] as String)),
        updatedByName: Value(row['updated_by_name'] as String),
        updatedByGroup: Value(row['updated_by_group'] as String),
        updatedAt: Value(updatedAt),
        isDeleted: Value(row['is_deleted'] as bool),
        dirty: const Value(false),
        syncStatus: const Value(SyncStatus.synced),
        serverUpdatedAt: Value(updatedAt),
      ),
    );
  }

  Future<List<HouseholdMember>> getDirtyHouseholdMembers() {
    return (select(
      householdMembers,
    )..where((m) => m.dirty.equals(true))).get();
  }

  Future<void> markHouseholdMemberSynced(
    String id,
    DateTime serverUpdatedAt,
  ) {
    return (update(householdMembers)..where((m) => m.id.equals(id))).write(
      HouseholdMembersCompanion(
        dirty: const Value(false),
        syncStatus: const Value(SyncStatus.synced),
        serverUpdatedAt: Value(serverUpdatedAt),
        updatedAt: Value(serverUpdatedAt),
      ),
    );
  }

  Future<void> upsertHouseholdMemberFromRemote(
    Map<String, dynamic> row,
  ) async {
    final id = row['id'] as String;
    final existing = await (select(
      householdMembers,
    )..where((m) => m.id.equals(id))).getSingleOrNull();
    if (existing != null && existing.dirty) return;

    final updatedAt = DateTime.parse(row['updated_at'] as String);
    await into(householdMembers).insertOnConflictUpdate(
      HouseholdMembersCompanion(
        id: Value(id),
        houseId: Value(row['house_id'] as String),
        fullName: Value(row['full_name'] as String),
        createdByName: Value(row['created_by_name'] as String),
        createdByGroup: Value(row['created_by_group'] as String),
        createdAt: Value(DateTime.parse(row['created_at'] as String)),
        updatedByName: Value(row['updated_by_name'] as String),
        updatedByGroup: Value(row['updated_by_group'] as String),
        updatedAt: Value(updatedAt),
        isDeleted: Value(row['is_deleted'] as bool),
        dirty: const Value(false),
        syncStatus: const Value(SyncStatus.synced),
        serverUpdatedAt: Value(updatedAt),
      ),
    );
  }

  /// Statuses are pull-only (admin-managed) — there's no local "dirty" case
  /// to protect against here, unlike houses/household members.
  Future<void> upsertStatusFromRemote({
    required String id,
    required String name,
    required String color,
    required int sortOrder,
    required bool isActive,
  }) {
    return into(statuses).insertOnConflictUpdate(
      StatusesCompanion(
        id: Value(id),
        name: Value(name),
        color: Value(color),
        sortOrder: Value(sortOrder),
        isActive: Value(isActive),
        serverUpdatedAt: Value(DateTime.now()),
      ),
    );
  }
}

class HouseWithStatus {
  const HouseWithStatus({required this.house, required this.status});

  final House house;
  final Status status;
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'jwtracking.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}
