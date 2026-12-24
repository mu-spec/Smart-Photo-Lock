import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../design_system/design_system.dart';

import '../screens/apps/apps_screen.dart';
import '../screens/home/home_screen.dart';
import '../screens/security/security_screen.dart';
import '../screens/settings/settings_screen.dart';
import '../screens/smart/smart_home_screen.dart';

/// Main shell for the five primary destinations. Tabs remain alive in an
/// IndexedStack so switching preserves their state and scroll positions.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _selectedIndex = 0;

  static const List<String> _titles = <String>[
    '', // Home draws its own compact teal brand header.
    'Apps',
    'Smart',
    'Security',
    'Settings',
  ];

  List<Widget> get _screens => <Widget>[
        HomeScreen(onNavigate: _selectTab, isActive: _selectedIndex == 0),
        AppsScreen(isActive: _selectedIndex == 1),
        SmartHomeScreen(isActive: _selectedIndex == 2),
        SecurityScreen(onNavigate: _selectTab, isActive: _selectedIndex == 3),
        const SettingsScreen(),
      ];

  void _selectTab(int index) {
    if (index == _selectedIndex) return;
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final DsPalette palette = context.dsColors;
    final bool isHome = _selectedIndex == 0;
    final Color statusBarColor = isHome ? palette.primary : palette.background;
    final Brightness statusIcons = isHome
        ? (palette.brightness == Brightness.light
            ? Brightness.light
            : Brightness.dark)
        : (palette.brightness == Brightness.light
            ? Brightness.dark
            : Brightness.light);
    final SystemUiOverlayStyle overlayStyle = SystemUiOverlayStyle(
      statusBarColor: statusBarColor,
      statusBarIconBrightness: statusIcons,
      statusBarBrightness: statusIcons == Brightness.light
          ? Brightness.dark
          : Brightness.light,
      systemNavigationBarColor: palette.surface,
      systemNavigationBarIconBrightness: palette.brightness == Brightness.light
          ? Brightness.dark
          : Brightness.light,
    );
    final double navLabelSize = MediaQuery.textScalerOf(context).scale(11);
    final double navHeight = navLabelSize <= 11
        ? 68
        : 56 + navLabelSize * 1.1;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: Scaffold(
        appBar: _selectedIndex == 0 ||
                _selectedIndex == 2 ||
                _selectedIndex == 3
            ? null
            : AppBar(title: Text(_titles[_selectedIndex])),
        body: IndexedStack(index: _selectedIndex, children: _screens),
        bottomNavigationBar: NavigationBar(
          height: navHeight,
          selectedIndex: _selectedIndex,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          onDestinationSelected: _selectTab,
          destinations: const <NavigationDestination>[
            NavigationDestination(
              key: Key('nav_home'),
              icon: Icon(Icons.home_outlined),
              label: 'Home',
            ),
            NavigationDestination(
              key: Key('nav_apps'),
              icon: Icon(Icons.apps_outlined),
              label: 'Apps',
            ),
            NavigationDestination(
              key: Key('nav_smart'),
              icon: Icon(Icons.auto_awesome_outlined),
              label: 'Smart',
            ),
            NavigationDestination(
              key: Key('nav_security'),
              icon: Icon(Icons.shield_outlined),
              label: 'Security',
            ),
            NavigationDestination(
              key: Key('nav_settings'),
              icon: Icon(Icons.settings_outlined),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }
}
