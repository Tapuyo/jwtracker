import 'package:flutter/material.dart';

/// Parses an admin-configured status/label color (e.g. '#9E9E9E') into a
/// Flutter Color. See database/SCHEMA.md — statuses.color / labels.color.
Color hexToColor(String hex) {
  final normalized = hex.replaceFirst('#', '');
  final withAlpha = normalized.length == 6 ? 'ff$normalized' : normalized;
  return Color(int.parse(withAlpha, radix: 16));
}
