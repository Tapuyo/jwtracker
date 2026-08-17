-- One-time fix: replace the randomly-generated status ids with the fixed
-- ones the app now expects (see SCHEMA.md "Default status ids are fixed
-- literals"). Safe to run now — nothing references these rows yet.
delete from statuses;

insert into statuses (id, name, color, sort_order) values
  ('11111111-1111-1111-1111-111111111101', 'Not Visited', '#9E9E9E', 0),
  ('11111111-1111-1111-1111-111111111102', 'Visited', '#42A5F5', 1),
  ('11111111-1111-1111-1111-111111111103', 'Interested', '#66BB6A', 2),
  ('11111111-1111-1111-1111-111111111104', 'Follow-up Needed', '#FFA726', 3),
  ('11111111-1111-1111-1111-111111111105', 'Regular Attendee', '#AB47BC', 4),
  ('11111111-1111-1111-1111-111111111106', 'Do Not Visit', '#E53935', 5);
