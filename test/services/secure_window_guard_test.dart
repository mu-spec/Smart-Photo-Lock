import 'package:flutter_test/flutter_test.dart';
import 'package:smart_app_lock/services/impl/static_overlay_lock_service.dart';
import 'package:smart_app_lock/services/secure_window_guard.dart';

void main() {
  test('FLAG_SECURE remains set until the final sensitive owner exits',
      () async {
    final StaticOverlayLockService overlay = StaticOverlayLockService();
    final SecureWindowLease timeline = SecureWindowGuard.acquire(overlay);
    final SecureWindowLease detail = SecureWindowGuard.acquire(overlay);

    expect((await timeline.enable()).isSuccess, isTrue);
    expect(overlay.secureWindow, isTrue);
    expect((await detail.enable()).isSuccess, isTrue);

    await timeline.release();
    expect(overlay.secureWindow, isTrue);
    await detail.release();
    expect(overlay.secureWindow, isFalse);
  });

  test('a lock challenge can release only its own screenshot lease',
      () async {
    final StaticOverlayLockService overlay = StaticOverlayLockService();
    final SecureWindowLease evidence = SecureWindowGuard.acquire(overlay);
    final SecureWindowLease challenge = SecureWindowGuard.acquire(overlay);

    await evidence.enable();
    await challenge.enable();
    await challenge.disable();
    expect(overlay.secureWindow, isTrue);

    await challenge.enable();
    expect(overlay.secureWindow, isTrue);
    await evidence.release();
    expect(overlay.secureWindow, isTrue);
    await challenge.release();
    expect(overlay.secureWindow, isFalse);
  });
}
