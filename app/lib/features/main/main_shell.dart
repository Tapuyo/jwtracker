import 'package:flutter/material.dart';

import '../../data/local/database.dart';
import '../home/home_screen.dart';
import '../map/map_screen.dart';
import '../reports/reports_screen.dart';
import '../settings/settings_screen.dart';

/// App shell once a profile exists: a bottom nav bar switching between the
/// four top-level tabs. Each tab keeps its own Scaffold/AppBar; this widget
/// only owns which one is visible.
class MainShell extends StatefulWidget {
  const MainShell({super.key, required this.database});

  final AppDatabase database;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _selectedIndex = 0;

  void _navigateTo(int index) => setState(() => _selectedIndex = index);

  @override
  Widget build(BuildContext context) {
    final tabs = [
      HomeScreen(database: widget.database, onNavigate: _navigateTo),
      MapScreen(database: widget.database),
      ReportsScreen(database: widget.database),
      SettingsScreen(database: widget.database),
    ];

    return Scaffold(
      body: IndexedStack(index: _selectedIndex, children: tabs),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: _navigateTo,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.map_outlined),
            selectedIcon: Icon(Icons.map),
            label: 'Houses',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart),
            label: 'Reports',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
