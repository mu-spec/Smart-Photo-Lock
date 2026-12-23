import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smart_app_lock/app/app_container.dart';
import 'package:smart_app_lock/app/app_scope.dart';
import 'package:smart_app_lock/data/models/protected_app.dart';
import 'package:smart_app_lock/ui/screens/security/security_screen.dart';

void main() {
  Widget host() => const MaterialApp(
        home: Scaffold(body: SecurityScreen()),
      );

  testWidgets('Security landing shows its heading, status card and six rows',
      (WidgetTester tester) async {
    await tester.pumpWidget(host());
    expect(find.text('Security'), findsOneWidget);
    expect(find.byKey(const Key('security_landing_status_card')), findsOneWidget);
    expect(find.byKey(const Key('security_category_group')), findsOneWidget);
    expect(find.text('Status unavailable'), findsOneWidget);
    expect(find.text('Protected app count unavailable'), findsOneWidget);
    expect(find.text('0 protected apps'), findsNothing);
    expect(find.text('Authentication'), findsOneWidget);
    expect(find.text('Protection & Permissions'), findsOneWidget);
    expect(find.text('Re-lock Settings'), findsOneWidget);
    expect(find.text('Intruder Protection'), findsOneWidget);
    expect(find.text('Notification Privacy'), findsOneWidget);
    expect(find.text('Security Activity'), findsOneWidget);
  });

  testWidgets('status card shows the saved protected-app count and opens activity',
      (WidgetTester tester) async {
    final AppContainer container = AppContainer.inMemory();
    await container.protectedApps.add(
      ProtectedApp(
        packageName: 'com.example.protected',
        label: 'Protected example',
        addedAt: DateTime(2026, 1, 1),
      ),
    );
    await tester.pumpWidget(
      AppScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SecurityScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1 protected app'), findsOneWidget);
    expect(find.text('Ready'), findsNothing,
        reason: 'an unconfigured app is not reported as Ready');
    await tester.tap(find.byKey(const Key('security_landing_status_card')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('security_center')), findsOneWidget);
  });

  testWidgets('category navigation opens a focused page and returns to landing',
      (WidgetTester tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('Re-lock Settings'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('grace_selector')), findsOneWidget);
    expect(find.byType(Radio<Duration>), findsNWidgets(4));
    final List<Radio<Duration>> radios = tester
        .widgetList<Radio<Duration>>(find.byType(Radio<Duration>))
        .toList();
    expect(radios.where((Radio<Duration> radio) =>
        radio.groupValue == radio.value), hasLength(1));
    expect(find.text('Choose when a protected app locks again.'), findsOneWidget);
    expect(find.text('Turning off the screen always locks protected apps '
        'immediately.'), findsOneWidget);

    await tester.tap(find.byTooltip('Back to Security'));
    await tester.pumpAndSettle();
    expect(find.text('Security Activity'), findsOneWidget);
    expect(find.byKey(const Key('grace_selector')), findsNothing);
  });
}
