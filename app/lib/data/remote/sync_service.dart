import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../local/database.dart';

/// Manual push-then-pull sync against Supabase (plan Section 2.4/2.5).
///
/// Push runs first so any local edits are safely on the server before pull
/// starts overwriting non-dirty local rows with the server's current
/// state — that ordering is also why, within each direction, parents are
/// synced before children: houses before household members (an FK on
/// `house_id`), and statuses before houses (an FK on `status_id`).
class SyncService {
  SyncService(this._db);

  final AppDatabase _db;

  SupabaseClient get _client => Supabase.instance.client;

  Future<void> sync() async {
    await _pushProfile();
    await _pushHouses();
    await _pushHouseholdMembers();
    await _pullProfile();
    await _pullStatuses();
    await _pullHouses();
    await _pullHouseholdMembers();
  }

  /// Uploads the local profile's text fields, plus the avatar image if one
  /// was picked and hasn't been uploaded yet. The `profiles` row itself
  /// already exists — created server-side by the `handle_new_user` trigger
  /// at sign-up — so this is always an update, never an insert.
  Future<void> _pushProfile() async {
    final profile = await _db.getMemberProfile();
    final authUserId = profile?.authUserId;
    if (profile == null || authUserId == null) return;

    var avatarUrl = profile.avatarRemoteUrl;
    final avatarPath = profile.avatarPath;
    if (avatarPath != null && avatarUrl == null) {
      avatarUrl = await _uploadAvatar(authUserId, avatarPath);
      await _db.updateLocalAvatar(
        avatarPath: avatarPath,
        avatarRemoteUrl: avatarUrl,
      );
    }

    await _client
        .from('profiles')
        .update({
          'full_name': profile.fullName,
          'group_number': profile.groupNumber,
          'role': profile.role,
          'phone': profile.phone,
          if (avatarUrl != null) 'avatar_url': avatarUrl,
        })
        .eq('id', authUserId);
  }

  /// Path convention `{user_id}/avatar.<ext>` so re-uploading (a changed
  /// picture) just overwrites the previous file instead of accumulating
  /// orphaned objects in the bucket.
  Future<String> _uploadAvatar(String userId, String localPath) async {
    final ext = p.extension(localPath).replaceFirst('.', '');
    final storagePath = '$userId/avatar.${ext.isEmpty ? 'jpg' : ext}';
    await _client.storage
        .from('avatars')
        .upload(
          storagePath,
          File(localPath),
          fileOptions: const FileOptions(upsert: true),
        );
    return _client.storage.from('avatars').getPublicUrl(storagePath);
  }

  /// Pulls the server's copy of the profile back down — picks up edits made
  /// from another device. The local avatar file itself is never
  /// downloaded, only its URL; the UI falls back to loading that URL over
  /// the network when there's no local file cached.
  Future<void> _pullProfile() async {
    final profile = await _db.getMemberProfile();
    final authUserId = profile?.authUserId;
    if (profile == null || authUserId == null) return;

    final row = await _client
        .from('profiles')
        .select()
        .eq('id', authUserId)
        .maybeSingle();
    if (row == null) return;

    await _db.updateLocalProfile(
      fullName: row['full_name'] as String,
      groupNumber: row['group_number'] as String,
      role: row['role'] as String?,
      phone: row['phone'] as String?,
    );

    final remoteAvatarUrl = row['avatar_url'] as String?;
    if (remoteAvatarUrl != null && remoteAvatarUrl != profile.avatarRemoteUrl) {
      await _db.updateLocalAvatar(
        avatarPath: profile.avatarPath,
        avatarRemoteUrl: remoteAvatarUrl,
      );
    }
  }

  Future<void> _pushHouses() async {
    final dirty = await _db.getDirtyHouses();
    if (dirty.isEmpty) return;

    final response = await _client
        .from('houses')
        .upsert(dirty.map(_houseToJson).toList())
        .select();

    for (final row in response) {
      await _db.markHouseSynced(
        row['id'] as String,
        DateTime.parse(row['updated_at'] as String),
      );
    }
  }

  Future<void> _pushHouseholdMembers() async {
    final dirty = await _db.getDirtyHouseholdMembers();
    if (dirty.isEmpty) return;

    final response = await _client
        .from('household_members')
        .upsert(dirty.map(_memberToJson).toList())
        .select();

    for (final row in response) {
      await _db.markHouseholdMemberSynced(
        row['id'] as String,
        DateTime.parse(row['updated_at'] as String),
      );
    }
  }

  Future<void> _pullStatuses() async {
    final rows = await _client.from('statuses').select();
    for (final row in rows) {
      await _db.upsertStatusFromRemote(
        id: row['id'] as String,
        name: row['name'] as String,
        color: row['color'] as String,
        sortOrder: row['sort_order'] as int,
        isActive: row['is_active'] as bool,
      );
    }
  }

  Future<void> _pullHouses() async {
    final rows = await _client.from('houses').select();
    for (final row in rows) {
      await _db.upsertHouseFromRemote(row);
    }
  }

  Future<void> _pullHouseholdMembers() async {
    final rows = await _client.from('household_members').select();
    for (final row in rows) {
      await _db.upsertHouseholdMemberFromRemote(row);
    }
  }

  Map<String, dynamic> _houseToJson(House h) => {
    'id': h.id,
    'latitude': h.latitude,
    'longitude': h.longitude,
    'name': h.name,
    'status_id': h.statusId,
    'description': h.description,
    'created_by_name': h.createdByName,
    'created_by_group': h.createdByGroup,
    'created_at': h.createdAt.toIso8601String(),
    'updated_by_name': h.updatedByName,
    'updated_by_group': h.updatedByGroup,
    'updated_at': h.updatedAt.toIso8601String(),
    'is_deleted': h.isDeleted,
  };

  Map<String, dynamic> _memberToJson(HouseholdMember m) => {
    'id': m.id,
    'house_id': m.houseId,
    'full_name': m.fullName,
    'created_by_name': m.createdByName,
    'created_by_group': m.createdByGroup,
    'created_at': m.createdAt.toIso8601String(),
    'updated_by_name': m.updatedByName,
    'updated_by_group': m.updatedByGroup,
    'updated_at': m.updatedAt.toIso8601String(),
    'is_deleted': m.isDeleted,
  };
}
