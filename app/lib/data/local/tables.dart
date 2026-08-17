import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

const uuidGenerator = Uuid();

/// Local per-marker sync state, surfaced directly in map/list UI.
/// See database/SCHEMA.md ("Sync status enum").
enum SyncStatus { synced, pending, conflict }

/// Single-row table: the local profile attached to every record/visit this
/// device creates. Backed by a real Supabase Auth account (email +
/// password) — see database/SCHEMA.md ("Authentication & profiles") — but
/// this row is the offline-first copy the rest of the app actually reads.
class MemberProfile extends Table {
  IntColumn get id => integer().customConstraint('NOT NULL CHECK (id = 1)')();

  // Supabase Auth identity.
  TextColumn get authUserId => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get phone => text().nullable()();

  TextColumn get fullName => text()();
  TextColumn get groupNumber => text()();
  TextColumn get role => text().nullable()();
  // Local file cache (for offline display) and the Supabase Storage URL
  // once the image has been uploaded/pulled — see SyncService._pushProfile.
  TextColumn get avatarPath => text().nullable()();
  TextColumn get avatarRemoteUrl => text().nullable()();

  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Sync cursor bookkeeping (e.g. last_pulled_at). Never sent to the server.
class SyncMeta extends Table {
  TextColumn get key => text()();
  TextColumn get value => text().nullable()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Optional manual-review queue for edits that raced with a server change
/// (plan Section 2.5). Empty table = the feature is simply unused.
class ConflictLog extends Table {
  TextColumn get id => text().clientDefault(() => uuidGenerator.v4())();
  // Named targetTable, not tableName, to avoid colliding with Table's own
  // tableName override used to customize the SQL table name.
  TextColumn get targetTable => text()();
  TextColumn get rowId => text()();
  TextColumn get localSnapshot => text()();
  TextColumn get serverSnapshot => text()();
  DateTimeColumn get detectedAt => dateTime()();
  BoolColumn get resolved => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Admin-configurable house status list (plan Section 2.7). Pulled from the
/// server; read-mostly on device.
@DataClassName('Status')
class Statuses extends Table {
  TextColumn get id => text().clientDefault(() => uuidGenerator.v4())();
  TextColumn get name => text()();
  TextColumn get color => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get serverUpdatedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Admin-configurable tag list (plan Section 2.7).
class Labels extends Table {
  TextColumn get id => text().clientDefault(() => uuidGenerator.v4())();
  TextColumn get name => text()();
  TextColumn get color => text().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get serverUpdatedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A mapped house/marker (plan Section 2.1/2.2). `id` is a client-generated
/// UUID so a house created offline already has its permanent id — see
/// database/SCHEMA.md ("IDs are client-generated UUIDs").
class Houses extends Table {
  TextColumn get id => text().clientDefault(() => uuidGenerator.v4())();
  RealColumn get latitude => real()();
  RealColumn get longitude => real()();
  TextColumn get name => text().nullable()();
  TextColumn get statusId => text().references(Statuses, #id)();
  TextColumn get description => text().nullable()();

  TextColumn get createdByName => text()();
  TextColumn get createdByGroup => text()();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get updatedByName => text()();
  TextColumn get updatedByGroup => text()();
  DateTimeColumn get updatedAt => dateTime()();

  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  // Local-only sync bookkeeping — has no equivalent column in the
  // Supabase schema. See database/SCHEMA.md ("Conflict detection").
  BoolColumn get dirty => boolean().withDefault(const Constant(true))();
  TextColumn get syncStatus =>
      textEnum<SyncStatus>().withDefault(Constant(SyncStatus.pending.name))();
  DateTimeColumn get serverUpdatedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Many-to-many join between houses and labels.
class HouseLabels extends Table {
  TextColumn get houseId =>
      text().references(Houses, #id, onDelete: KeyAction.cascade)();
  TextColumn get labelId => text().references(Labels, #id)();

  @override
  Set<Column> get primaryKey => {houseId, labelId};
}

/// A person living at a house (plan Section 2.2). Tapping one opens their
/// own visit history, separate from the house-level record.
class HouseholdMembers extends Table {
  TextColumn get id => text().clientDefault(() => uuidGenerator.v4())();
  TextColumn get houseId =>
      text().references(Houses, #id, onDelete: KeyAction.cascade)();
  TextColumn get fullName => text()();

  TextColumn get createdByName => text()();
  TextColumn get createdByGroup => text()();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get updatedByName => text()();
  TextColumn get updatedByGroup => text()();
  DateTimeColumn get updatedAt => dateTime()();

  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  BoolColumn get dirty => boolean().withDefault(const Constant(true))();
  TextColumn get syncStatus =>
      textEnum<SyncStatus>().withDefault(Constant(SyncStatus.pending.name))();
  DateTimeColumn get serverUpdatedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Append-only visit log entry (plan Section 2.3) — deliberately has no
/// updatedAt/updatedBy. Corrections go through `isDeleted`, not editing;
/// see database/SCHEMA.md ("Visits are append-only").
class Visits extends Table {
  TextColumn get id => text().clientDefault(() => uuidGenerator.v4())();
  TextColumn get houseId =>
      text().references(Houses, #id, onDelete: KeyAction.cascade)();
  // Null means a general house visit rather than a specific person.
  TextColumn get householdMemberId => text()
      .nullable()
      .references(HouseholdMembers, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get visitDate => dateTime()();
  TextColumn get visitedByName => text()();
  TextColumn get visitedByGroup => text()();
  TextColumn get notes => text().nullable()();

  DateTimeColumn get createdAt => dateTime()();

  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  BoolColumn get dirty => boolean().withDefault(const Constant(true))();
  TextColumn get syncStatus =>
      textEnum<SyncStatus>().withDefault(Constant(SyncStatus.pending.name))();
  DateTimeColumn get serverUpdatedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
