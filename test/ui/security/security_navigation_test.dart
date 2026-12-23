import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_app_lock/ui/screens/security/security_screen.dart';

void main() {
  Widget host() => const MaterialApp(
        home: Scaffold(body: SecurityScreen()),
      );

  testWidgets('Security landing shows the six focused categories',
      (WidgetTester tester) async {
    await tester.pumpWidget(host());
    expect(find.text('Authentication'), findsOneWidget);
    expect(find.text('Protection & Permissions'), findsOneWidget);
    expect(find.text('Re-lock Settings'), findsOneWidget);
    expect(find.text('Intruder Protection'), findsOneWidget);
    expect(find.text('Notification Privacy'), findsOneWidget);
    expect(find.text('Security Activity'), findsOneWidget);
  });

  testWidgets('category navigation opens a focused page and returns to landing',
      (WidgetTester tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('Re-lock Settings'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('grace_selector')), findsOneWidget);
    expect(find.text('How soon a protected app re-locks after you leave it. '
        'The screen turning off always re-locks immediately.'), findsOneWidget);

    await tester.tap(find.byTooltip('Back to Security'));
    await tester.pumpAndSettle();
    expect(find.text('Security Activity'), findsOneWidget);
    expect(find.byKey(const Key('grace_selector')), findsNothing);
  });
}
