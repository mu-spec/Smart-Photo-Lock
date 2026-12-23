import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smart_app_lock/app/app.dart';
import 'package:smart_app_lock/ui/screens/apps/apps_screen.dart';
import 'package:smart_app_lock/ui/screens/home/home_screen.dart';
import 'package:smart_app_lock/ui/screens/settings/settings_screen.dart';
import 'package:smart_app_lock/ui/screens/smart/profiles_screen.dart';

/// The shell keeps the five primary destinations reachable and alive.
void main() {
  Future<void> openTab(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  testWidgets('home tab is shown first, other tabs are offstage',
      (WidgetTester tester) async {
    await tester.pumpWidget(const SmartAppLockApp());

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text(AppsScreen.description), findsNothing);
    expect(find.text(SettingsScreen.description), findsNothing);
  });

  testWidgets('bottom navigation switches between all five tabs',
      (WidgetTester tester) async {
    await tester.pumpWidget(const SmartAppLockApp());

    await openTab(tester, 'nav_apps');
    expect(find.text(AppsScreen.title), findsOneWidget);

    await openTab(tester, 'nav_smart');
    expect(find.byKey(const Key('smart_home_screen')), findsOneWidget);
    await tester.tap(find.byKey(const Key('smart_home_rules')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('smart_rules_list')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await openTab(tester, 'nav_security');
    expect(find.text('Security'), findsOneWidget);
    expect(find.text('Authentication'), findsOneWidget);

    await openTab(tester, 'nav_settings');
    expect(find.text(SettingsScreen.description), findsOneWidget);

    await openTab(tester, 'nav_home');
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text(SettingsScreen.description), findsNothing);
  });

  testWidgets('four Home shortcuts open their existing destinations',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SmartAppLockApp());

    await tester.ensureVisible(find.byKey(const Key('quick_access_apps')));
    await tester.tap(find.byKey(const Key('quick_access_apps')));
    await tester.pumpAndSettle();
    expect(find.text(AppsScreen.title), findsOneWidget);

    await openTab(tester, 'nav_home');
    await tester.ensureVisible(find.byKey(const Key('quick_access_smart_rules')));
    await tester.tap(find.byKey(const Key('quick_access_smart_rules')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('smart_home_screen')), findsOneWidget);

    await openTab(tester, 'nav_home');
    await tester.ensureVisible(find.byKey(const Key('quick_access_profiles')));
    await tester.tap(find.byKey(const Key('quick_access_profiles')));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilesScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.ensureVisible(
        find.byKey(const Key('quick_access_security_center')));
    await tester.tap(find.byKey(const Key('quick_access_security_center')));
    await tester.pumpAndSettle();
    expect(find.text('Security'), findsOneWidget);
    expect(find.text('Security Activity'), findsOneWidget);
  });
}
