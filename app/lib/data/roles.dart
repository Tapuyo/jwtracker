/// Fixed list of congregation roles offered on the profile form. Kept as a
/// flat list (not a table) since it's a small, rarely-changing set — see
/// the equivalent tradeoff note for statuses/labels in database/SCHEMA.md
/// if this ever needs to grow into something admin-editable.
const kMemberRoles = <String>[
  'Publisher',
  'Regular Pioneer',
  'Auxiliary Pioneer',
  'Ministerial Servant',
  'Elder',
];
