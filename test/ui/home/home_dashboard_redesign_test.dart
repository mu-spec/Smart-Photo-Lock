import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smart_app_lock/app/app_container.dart';
import 'package:smart_app_lock/app/app_scope.dart';
import 'package:smart_app_lock/app/theme/app_theme.dart';
import 'package:smart_app_lock/data/models/app_security_level.dart';
import 'package:smart_app_lock/data/models/protected_app.dart';
import 'package:smart_app_lock/ui/screens/home/home_screen.dart';
import 'package:smart_app_lock/ui/screens/smart/profiles_screen.dart';
import 'package:smart_app_lock/ui/shell/main_shell.dart';

void main() {
  testWidgets('Home shows saved app counts and the saved active profile',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(720, 1520);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final AppContainer container = AppContainer.inMemory();
    await container.protectedApps.add(
      ProtectedApp(
        packageName: 'com.example.sensitive',
        label: 'Sensitive app',
        addedAt: DateTime(2026, 1, 1),
        securityLevel: AppSecurityLevel.sensitive,
      ),
    );
    await container.protectedApps.add(
      ProtectedApp(
        packageName: 'com.example.critical',
        label: 'Critical app',
        addedAt: DateTime(2026, 1, 2),
        securityLevel: AppSecurityLevel.critical,
      ),
    );

    await tester.pumpWidget(
      AppScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          home: const MainShell(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsOneWidget);
    final Rect viewport = tester.getRect(find.byKey(const Key('home_dashboard')));
    final Rect lastTile =
        tester.getRect(find.byKey(const Key('quick_access_security_center')));
    expect(lastTile.bottom, lessThanOrEqualTo(viewport.bottom));
    expect(find.byKey(const Key('home_brand_header')), findsOneWidget);
    expect(find.text('2 apps'), findsOneWidget);
    expect(find.text('Mixed'), findsOneWidget);
    expect(find.text('App level'), findsOneWidget);
    expect(find.text('0 · 1 · 1'), findsNothing);
    expect(find.text('Std · Sens · Crit'), findsNothing);
    expect(find.text('Normal'), findsOneWidget);
    expect(find.text('Phase 5 Complete'), findsNothing);
    expect(find.text('Coming in the next phases'), findsNothing);
    expect(find.text('Welcome back — everything you protect lives here.'),
        findsNothing);
  });

  testWidgets('Home has exactly the four approved quick destinations',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(720, 1520);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: MainShell()));
    await tester.pumpAndSettle();

    final List<String> tileKeys = <String>[
      'quick_access_apps',
      'quick_access_smart_rules',
      'quick_access_profiles',
      'quick_access_security_center',
    ];
    for (final String key in tileKeys) {
      expect(find.byKey(Key(key)), findsOneWidget);
    }
    final double tileHeight =
        tester.getSize(find.byKey(Key(tileKeys.first))).height;
    for (final String key in tileKeys.skip(1)) {
      expect(tester.getSize(find.byKey(Key(key))).height, tileHeight);
    }
    expect(find.text('Security Profiles'), findsOneWidget);
    expect(find.byKey(const Key('quick_access_settings')), findsNothing);
  });
}
