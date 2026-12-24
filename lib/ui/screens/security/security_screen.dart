import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_container.dart';
import '../../../app/app_scope.dart';
import '../../../app/router.dart';
import '../../../data/repositories/lock_settings_repository.dart';
import '../../../data/storage/preferences_store.dart';
import '../../../design_system/design_system.dart';
import '../../../security/credentials/auth_type.dart';
import '../../../security/credentials/biometric_binding.dart';
import '../../../security/credentials/biometric_enablement.dart';
import '../../../security/credentials/credential_manager.dart';
import '../../../security/credentials/credential_state.dart';
import '../../../security/intruder/intruder_defense_settings.dart';
import '../../../security/intruder/intruder_evidence_service.dart';
import '../../../services/accessibility_lock_service.dart';
import '../../../services/capability_monitor.dart';
import '../../../services/installed_apps_service.dart';
import '../../../services/overlay_lock_service.dart';
import '../../../utilities/result.dart';
import '../../widgets/secure_storage_unavailable.dart';
import 'app_credential_verification.dart';
import 'intruder_settings_screen.dart';
import 'notification_privacy_screen.dart';
import 'security_center_section.dart';
import 'security_timeline_screen.dart';

/// Security destination with a compact category landing and focused
/// authentication, permissions, re-lock, intruder, notification and activity
/// surfaces. Existing capability setup routes and owner-verification gates
/// remain the source of truth for each action.
class SecurityScreen extends StatefulWidget {
  const SecurityScreen({super.key, this.isActive = true, this.onNavigate});

  /// Whether the Security tab is the visible tab (the shell keeps every tab
  /// alive). Drives the Security Center's refresh on tab return.
  final bool isActive;

  /// Main-shell tab switch, used by the Security Center's "Manage apps".
  final ValueChanged<int>? onNavigate;

  static const String description =
      'An overview of your protection, plus your unlock and protection '
      'settings.';

  /// The Re-lock grace options (one definition, in the state below). Public
  /// so the Phase 9 / M3 re-lock recommendation is pinned to them by tests.
  static const List<(String, Duration)> graceOptions =
      _SecurityScreenState.graceOptions;

  /// H-3: shown when biometric hardware exists but no usable biometric is
  /// enrolled. A secure device lock alone never enables biometric unlock.
  static const String biometricNotEnrolledMessage =
      'No fingerprint or face unlock is enrolled on this device. '
      'Enroll one in Android Settings, then try again.';
  static const String biometricUnavailableMessage =
      'Biometric authentication is not available on this device.';

  /// H-3 F4: the primary app credential was not verified (Back, cancel,
  /// wrong credential, lockout) or changed before the save.
  static const String biometricNotEnabledMessage =
      'Biometric unlock was not enabled.';

  static const String randomizedTitle = 'Randomized keypad';
  static const String randomizedSubtitle = 'Shuffle PIN digits';

  static const String patternVisibilityTitle = 'Show pattern';
  static const String patternVisibilitySubtitle = 'Show the drawing trail';

  static const String setPinTitle = 'Set up PIN';
  static const String changePinTitle = 'Change PIN';
  static const String setPatternTitle = 'Set up pattern';
  static const String changePatternTitle = 'Change pattern';
  static const String pinChangedMessage = 'PIN changed ✓';
  static const String patternChangedMessage = 'Pattern changed ✓';
  static const String couldNotSaveMessage = 'Could not save the setting.';

  // Phase 12 / M2: owner-only intruder defense controls.
  static const String intruderPhotoTitle = 'Intruder photo';
  static const String intruderPhotoSubtitle =
      'After repeated wrong PINs or patterns on a locked app, take one '
      'front-camera photo while the lock screen is open. Stored encrypted '
      'on this device only.';
  static const String intruderAlarmTitle = 'Intruder alarm';
  static const String intruderAlarmSubtitle =
      'Sound a 30-second alert after repeated wrong attempts. Respects Do '
      'Not Disturb and silent mode.';
  static const String intruderNotChangedMessage =
      'Not changed. Verify with your app PIN or pattern to change this.';
  static const String intruderCameraDeniedMessage =
      'Camera permission is required for intruder photos. Nothing was '
      'enabled.';
  static const String intruderUnavailableMessage =
      'Intruder protection settings could not be read on this device.';

  /// Phase 12 / M3 (R-4) — explicit consent before intruder photos are
  /// enabled (shown after owner verification, before any permission
  /// request).
  static const String intruderConsentTitle = 'Allow intruder photos?';
  static const String intruderConsentBody =
      'When someone enters the wrong PIN or pattern on a locked app the '
      'configured number of times, Smart App Lock takes ONE front-camera '
      'photo while its lock screen is open (Android shows the camera '
      'indicator). Photos are encrypted, stay on this device, are never '
      'uploaded or shared, and are deleted after 30 days. Only you can '
      'view or delete them, after verifying your app PIN or pattern. You '
      'can turn this off at any time; existing photos are kept until you '
      'delete them.';
  static const String intruderConsentDeclinedMessage =
      'Not enabled. Intruder photos stay off.';
  static const String intruderSettingsTitle = 'Intruder settings & photos';
  static const String intruderSettingsSubtitle =
      'Trigger threshold, camera permission status, stored photos';

  @override
  State<SecurityScreen> createState() => _SecurityScreenState();
}

class _SecurityScreenState extends State<SecurityScreen>
    with WidgetsBindingObserver {
  _SecurityCategory? _selectedCategory;
  StreamSubscription<CapabilityChange>? _capabilitySubscription;

  /// Cached settings (null while loading).
  bool? _randomized;
  bool? _patternVisible;
  bool _hasPin = false;
  bool _statusLoaded = false;
  // F-KEY-1 G-7: the last credential-state read failed.
  bool _credentialUnavailable = false;
  bool _hasPattern = false;
  bool _biometricEnrolled = false;

  /// Phase 12 / M2 intruder defense switches (false until loaded).
  bool _intruderPhoto = false;
  bool _intruderAlarm = false;
  bool _intruderWritable = false;
  bool _intruderLoaded = false;
  bool _intruderBusy = false;

  /// H-3 F4: true while a biometric enable/disable is in progress, so a
  /// duplicate tap cannot start a second (stale) operation.
  bool _biometricBusy = false;

  /// Phase 4B: usage-access capability state (false until loaded).
  bool _usageAccessGranted = false;
  bool _usageAccessReadable = false;

  /// Phase 4C: accessibility fallback state (false until loaded).
  bool _accessibilityEnabled = false;
  bool _accessibilityReadable = false;

  /// Phase 4D: overlay (draw-over-apps) capability state (false until
  /// loaded).
  bool _overlayGranted = false;
  bool _overlayReadable = false;
  bool _capabilitiesLoaded = false;

  /// Phase 4 UX: persisted grant history per capability (false until the
  /// capability has been observed granted at least once). Combined with
  /// the LIVE state this distinguishes first-install setup (never
  /// granted) from revocation (previously granted, now missing).
  bool _accessibilityEverGranted = false;
  bool _overlayEverGranted = false;

  /// Phase 5L: the configured re-lock grace period in whole seconds.
  /// Zero = immediate re-lock. Null while loading.
  int? _graceSeconds;

  /// Phase 9 / M2: bumped after each grace change so the Security Center
  /// re-reads the score's settings input.
  int _settingsRevision = 0;

  /// The grace options offered by the Re-lock section.
  static const List<(String, Duration)> graceOptions = <(String, Duration)>[
    ('Immediately', Duration.zero),
    ('30 seconds', Duration(seconds: 30)),
    ('1 minute', Duration(minutes: 1)),
    ('5 minutes', Duration(minutes: 5)),
  ];

  /// The index of the persisted option, or -1 while loading / if it is not
  /// one of the offered values (never imply that Immediately is selected).
  int get _graceIndex {
    final int? seconds = _graceSeconds;
    if (seconds == null) {
      return -1;
    }
    for (int i = 0; i < graceOptions.length; i++) {
      if (graceOptions[i].$2.inSeconds == seconds) {
        return i;
      }
    }
    return -1;
  }

  String get _graceSummary {
    final int? seconds = _graceSeconds;
    if (seconds == null) {
      return 'Loading re-lock preference';
    }
    if (seconds == 0) {
      return 'Immediately';
    }
    final int index = _graceIndex;
    final String delay = index >= 0
        ? graceOptions[index].$1.toLowerCase()
        : '$seconds seconds';
    return 'After $delay';
  }

  /// A capability that was granted before and is now missing.
  bool get _hasRevokedCapability =>
      (!_overlayGranted && _overlayEverGranted) ||
      (!_accessibilityEnabled && _accessibilityEverGranted);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadStatus();
    // Phase 4F: a revoked capability (detected anywhere) marks the tab
    // and the next status reload reflects it.
    _capabilitySubscription =
        AppScope.read(context)?.capabilityMonitor.changes.listen(
      (change) {
        if (!mounted || change.state != CapabilityState.revoked) {
          return;
        }
        // Reload the live snapshot (permission rows and badge); the
        // Security Center re-checks Protection Health itself.
        _loadStatus();
      },
    );
  }

  @override
  void didUpdateWidget(SecurityScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive && !widget.isActive) {
      _selectedCategory = null;
    }
  }

  @override
  void dispose() {
    _capabilitySubscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Phase 4G repair: grants and revocations happen in the SYSTEM
  /// settings — when the app returns to the foreground the capability
  /// rows must reflect reality without an app restart. The setup flows
  /// and the capability monitor also refresh, but this keeps the
  /// Security tab itself current on every resume.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadStatus();
    }
  }

  Future<void> _loadStatus() async {
    final AppContainer? container = AppScope.read(context);
    if (container == null) {
      return; // no container in scope (pure widget tests)
    }
    final CredentialManager auth = container.auth;
    unawaited(_loadIntruderSettings(container));
    // Phase 4F repair: resolve the shared capability bridges BEFORE any
    // await — BuildContext must never be read across an async gap.
    final InstalledAppsService installedApps = container.installedAppsService;
    final AccessibilityLockService accessibility = container.accessibility;
    final OverlayLockService overlay = container.overlay;
    final PreferencesStore preferences = container.preferences;
    final LockSettingsRepository lockSettings = container.lockSettings;

    final Result<CredentialState> statusResult = await auth.status();
    if (!mounted) {
      return;
    }
    // F-KEY-1 G-7: an unreadable credential state is shown as such (never
    // as "no PIN / no pattern").
    if (_credentialUnavailable != statusResult.isFailure || !_statusLoaded) {
      setState(() {
        _credentialUnavailable = statusResult.isFailure;
        _statusLoaded = true;
      });
    }
    final CredentialState? state = statusResult.valueOrNull;
    if (state == null) {
      // Credentials could not be read. Do not infer that any permission is
      // disabled; mark those states unknown until a later refresh succeeds.
      setState(() {
        _capabilitiesLoaded = true;
        _usageAccessReadable = false;
        _accessibilityReadable = false;
        _overlayReadable = false;
      });
      return;
    }
    // Phase 4B: usage-access capability state, read from the SAME shared
    // service the lock engine will use.
    final Result<bool> usage = await installedApps.hasUsageAccess();
    final bool usageAccessGranted =
        usage.isSuccess && usage.valueOrNull == true;
    // Phase 4C: accessibility fallback state from the shared bridge.
    final Result<bool> accessibilityState =
        await accessibility.isServiceEnabled();
    final bool accessibilityEnabled = accessibilityState.isSuccess &&
        accessibilityState.valueOrNull == true;
    // Phase 4D: overlay capability state from the shared bridge.
    final Result<bool> overlayState = await overlay.canDrawOverlays();
    final bool overlayGranted =
        overlayState.isSuccess && overlayState.valueOrNull == true;

    // Phase 4 UX: grant history — a capability observed granted is
    // recorded (idempotent) and counted as ever-granted; a missing
    // capability reads its persisted history to classify setup vs
    // revocation.
    if (usageAccessGranted) {
      await preferences.markCapabilityEverGranted('usageAccess');
    }
    bool accessibilityEver = accessibilityEnabled;
    if (accessibilityEnabled) {
      await preferences.markCapabilityEverGranted('accessibility');
    } else {
      accessibilityEver =
          await preferences.wasCapabilityEverGranted('accessibility');
    }
    bool overlayEver = overlayGranted;
    if (overlayGranted) {
      await preferences.markCapabilityEverGranted('overlay');
    } else {
      overlayEver = await preferences.wasCapabilityEverGranted('overlay');
    }

    // Phase 5L: the configured re-lock grace (fail-quiet: a storage
    // failure leaves the previous value in place).
    int? graceSeconds;
    final Result<Duration> grace = await lockSettings.getGracePeriod();
    if (grace.isSuccess) {
      final Duration period = grace.valueOrNull ?? Duration.zero;
      graceSeconds = period.isNegative ? 0 : period.inSeconds;
    }

    // Phase 4G: re-send the protection state to native on every load
    // (unchanged). Its health result is no longer shown here: the Security
    // Center displays the Phase 7 Protection Health report instead.
    await container.protectionBootstrap.synchronize();

    if (!mounted) {
      return;
    }
    setState(() {
      _randomized = state.randomizedKeypadEnabled;
      _patternVisible = state.patternVisibilityEnabled;
      _hasPin = state.hasEnrolled(AuthType.pin);
      _hasPattern = state.hasEnrolled(AuthType.pattern);
      _biometricEnrolled = state.hasEnrolled(AuthType.biometric);
      _usageAccessGranted = usageAccessGranted;
      _usageAccessReadable = usage.isSuccess;
      _accessibilityEnabled = accessibilityEnabled;
      _accessibilityReadable = accessibilityState.isSuccess;
      _overlayGranted = overlayGranted;
      _overlayReadable = overlayState.isSuccess;
      _capabilitiesLoaded = true;
      _accessibilityEverGranted = accessibilityEver;
      _overlayEverGranted = overlayEver;
      if (graceSeconds != null) {
        _graceSeconds = graceSeconds;
      }
    });
  }

  // -- PIN / pattern lifecycle ----------------------------------------------

  Future<void> _onPinTap() async {
    if (!_hasPin) {
      // CR-3: adding a PIN goes through the change flow. It verifies an
      // EXISTING app credential first whenever one exists (initial
      // enrollment, with no credential at all, needs none). The setup
      // route itself would be refused by the credential manager's write
      // gate if a credential already exists.
      await Navigator.of(context).pushNamed(RouteNames.pinChange);
      // Refresh after the setup fall-through so the row flips to
      // "Change PIN" the moment a PIN now exists.
      if (mounted) {
        await _loadStatus();
      }
      return;
    }
    final bool? changed =
        await Navigator.of(context).pushNamed<bool>(RouteNames.pinChange);
    if (!mounted || changed != true) {
      return;
    }
    // Refresh credential state (e.g. a new PIN length) instead of showing
    // stale values.
    await _loadStatus();
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(SecurityScreen.pinChangedMessage)),
    );
  }

  /// Phase 4B: opens the usage-access setup flow (detect → explain →
  /// settings → recheck), then refreshes the capability state.
  Future<void> _onUsageAccessTap() async {
    final container = AppScope.read(context);
    if (container == null) {
      return;
    }
    await Navigator.of(context).pushNamed(RouteNames.usageAccess);
    if (mounted) {
      await _loadStatus();
    }
  }

  /// Phase 4C: opens the accessibility setup flow (disclosure → system
  /// settings → recheck), then refreshes the capability state.
  Future<void> _onAccessibilityTap() async {
    final container = AppScope.read(context);
    if (container == null) {
      return;
    }
    await Navigator.of(context).pushNamed(RouteNames.accessibilitySetup);
    if (mounted) {
      await _loadStatus();
    }
  }

  /// Phase 4E: opens the centralized permission setup (Enabled / Action
  /// Required overview), then refreshes capability state.
  Future<void> _onPermissionSetupTap() async {
    final container = AppScope.read(context);
    if (container == null) {
      return;
    }
    await Navigator.of(context).pushNamed(RouteNames.permissionSetup);
    if (mounted) {
      await _loadStatus();
    }
  }

  /// Phase 4D: opens the overlay setup flow (disclosure → system
  /// settings → recheck), then refreshes the capability state.
  Future<void> _onOverlayTap() async {
    final container = AppScope.read(context);
    if (container == null) {
      return;
    }
    await Navigator.of(context).pushNamed(RouteNames.overlaySetup);
    if (mounted) {
      await _loadStatus();
    }
  }

  Future<void> _onPatternTap() async {
    if (!_hasPattern) {
      // CR-3: adding a pattern goes through the change flow. It verifies an
      // EXISTING app credential first whenever one exists (initial
      // enrollment, with no credential at all, needs none). The setup
      // route itself would be refused by the credential manager's write
      // gate if a credential already exists.
      await Navigator.of(context).pushNamed(RouteNames.patternChange);
      // Refresh after the setup fall-through so the row flips to
      // "Change pattern" the moment a pattern now exists.
      if (mounted) {
        await _loadStatus();
      }
      return;
    }
    final bool? changed =
        await Navigator.of(context).pushNamed<bool>(RouteNames.patternChange);
    if (!mounted || changed != true) {
      return;
    }
    // Refresh credential state instead of showing stale values.
    await _loadStatus();
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(SecurityScreen.patternChangedMessage)),
    );
  }

  // -- toggles --------------------------------------------------------------

  Future<void> _loadIntruderSettings(AppContainer container) async {
    final IntruderSettingsRead read;
    try {
      read = await container.intruderDefenseSettings.read();
    } catch (_) {
      if (mounted) setState(() => _intruderLoaded = true);
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _intruderLoaded = true;
      _intruderPhoto = read.settings.evidenceEnabled;
      _intruderAlarm = read.settings.alarmEnabled;
      _intruderWritable = read.writable;
    });
  }

  /// Phase 12 / M2: change an intruder option. BOTH directions require the
  /// primary app credential (H-3 F4 verification) plus a fresh re-check;
  /// enabling the photo additionally requires the CAMERA permission, which
  /// is requested only here, after the owner was verified. Nothing is
  /// saved unless every step succeeds.
  Future<void> _setIntruderOption({
    required bool photo,
    required bool value,
  }) async {
    final AppContainer? container = AppScope.read(context);
    if (container == null || _intruderBusy) {
      return;
    }
    setState(() => _intruderBusy = true);
    try {
      final CredentialManager auth = container.auth;
      final AppCredentialVerificationResult verification =
          await verifyPrimaryAppCredential(Navigator.of(context), auth);
      if (!mounted) {
        return;
      }
      if (!verification.isVerified) {
        _showBiometricMessage(SecurityScreen.intruderNotChangedMessage);
        return;
      }
      final CredentialState? fresh = (await auth.status()).valueOrNull;
      if (!mounted) {
        return;
      }
      final AuthType verifiedMethod = verification.method!;
      final DateTime? lockedUntil = fresh?.lockedOutUntil;
      if (fresh == null ||
          fresh.primary != verifiedMethod ||
          !fresh.hasEnrolled(verifiedMethod) ||
          (lockedUntil != null && DateTime.now().isBefore(lockedUntil))) {
        _showBiometricMessage(SecurityScreen.intruderNotChangedMessage);
        return;
      }
      if (photo && value) {
        // Phase 12 / M3 (R-4): explicit informed consent, after
        // verification and before the camera permission request. Declining
        // requests nothing and writes nothing.
        final bool consented = await showDialog<bool>(
              context: context,
              builder: (BuildContext ctx) => AlertDialog(
                title: const Text(SecurityScreen.intruderConsentTitle),
                content: const SingleChildScrollView(
                  child: Text(SecurityScreen.intruderConsentBody),
                ),
                actions: <Widget>[
                  TextButton(
                    key: const Key('intruder_consent_decline'),
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: const Text('Not now'),
                  ),
                  TextButton(
                    key: const Key('intruder_consent_accept'),
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: const Text('I agree'),
                  ),
                ],
              ),
            ) ??
            false;
        if (!mounted) {
          return;
        }
        if (!consented) {
          _showBiometricMessage(SecurityScreen.intruderConsentDeclinedMessage);
          return;
        }
        final IntruderEvidenceService camera =
            container.intruderEvidenceService;
        CameraPermissionState permission = await camera.cameraPermission();
        if (permission != CameraPermissionState.granted) {
          permission = await camera.requestCameraPermission();
        }
        if (!mounted) {
          return;
        }
        if (permission != CameraPermissionState.granted) {
          _showBiometricMessage(SecurityScreen.intruderCameraDeniedMessage);
          return;
        }
      }
      final IntruderDefenseSettingsStore store =
          container.intruderDefenseSettings;
      final IntruderSettingsRead current = await store.read();
      if (!mounted) {
        return;
      }
      if (!current.writable) {
        _showBiometricMessage(SecurityScreen.intruderUnavailableMessage);
        return;
      }
      final IntruderDefenseSettings next = photo
          ? current.settings.copyWith(evidenceEnabled: value)
          : current.settings.copyWith(alarmEnabled: value);
      final bool saved = await store.write(next);
      if (!mounted) {
        return;
      }
      if (!saved) {
        _showBiometricMessage(SecurityScreen.couldNotSaveMessage);
        return;
      }
      // Revoked consent takes effect at once for in-flight work (pending
      // capture aborted, alarm or pending alarm start silenced).
      container.intruderDefense.onSettingsChanged(next);
      setState(() {
        _intruderPhoto = next.evidenceEnabled;
        _intruderAlarm = next.alarmEnabled;
        _intruderWritable = true;
      });
    } finally {
      if (mounted) {
        setState(() => _intruderBusy = false);
      }
    }
  }

  /// Phase 13 / M1 — opens the owner-only Security timeline (fresh
  /// PIN/pattern verification inside [openSecurityTimeline]).
  Future<void> _openSecurityTimeline() async {
    final AppContainer? container = AppScope.read(context);
    if (container == null) {
      return;
    }
    await openSecurityTimeline(context, container);
  }

  /// Phase 14 / M1 — opens per-app notification privacy (viewing needs no
  /// verification; weakening a mode verifies freshly inside the screen).
  Future<void> _openNotificationPrivacy() async {
    final AppContainer? container = AppScope.read(context);
    if (container == null) {
      return;
    }
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
      settings: const RouteSettings(name: notificationPrivacyRouteName),
      builder: (_) => NotificationPrivacyScreen(container: container),
    ));
  }

  /// Phase 12 / M3 — opens Intruder settings. Viewing settings needs no
  /// verification (no evidence content is shown); every change and the
  /// evidence viewer verify freshly. Re-reads the switches on return.
  Future<void> _openIntruderSettings() async {
    final AppContainer? container = AppScope.read(context);
    if (container == null) {
      return;
    }
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
      settings: const RouteSettings(name: intruderSettingsRouteName),
      builder: (_) => IntruderSettingsScreen(container: container),
    ));
    if (!mounted) {
      return;
    }
    final IntruderSettingsRead r =
        await container.intruderDefenseSettings.read();
    if (!mounted) {
      return;
    }
    setState(() {
      _intruderPhoto = r.settings.evidenceEnabled;
      _intruderAlarm = r.settings.alarmEnabled;
      _intruderWritable = r.writable;
    });
  }

  Future<void> _setRandomized(bool value) async {
    setState(() => _randomized = value); // optimistic
    final auth = AppScope.read(context)?.auth;
    if (auth == null) {
      setState(() => _randomized = !value);
      return;
    }
    final result = await auth.setRandomizedKeypadEnabled(value);
    if (!mounted) {
      return;
    }
    if (result.isFailure) {
      setState(() => _randomized = !value); // revert
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(SecurityScreen.couldNotSaveMessage)),
      );
    }
  }

  Future<void> _setPatternVisible(bool value) async {
    setState(() => _patternVisible = value); // optimistic
    final auth = AppScope.read(context)?.auth;
    if (auth == null) {
      setState(() => _patternVisible = !value);
      return;
    }
    final result = await auth.setPatternVisibilityEnabled(value);
    if (!mounted) {
      return;
    }
    if (result.isFailure) {
      setState(() => _patternVisible = !value); // revert
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(SecurityScreen.couldNotSaveMessage)),
      );
    }
  }

  // -- Open an existing control from a recommendation -----------------------

  /// Opens the focused category without changing the recommended setting.
  Future<void> _showSetting(SecurityCenterTarget target) async {
    if (!mounted) return;
    setState(() {
      _selectedCategory = target == SecurityCenterTarget.authentication
          ? _SecurityCategory.authentication
          : _SecurityCategory.relock;
    });
  }

  // -- re-lock grace (Phase 5L) ---------------------------------------------

  /// Persists the selected grace period and applies it to the shared
  /// access controller immediately — no restart needed.
  Future<void> _setGrace(Duration period) async {
    await _applyGrace(period);
    // Phase 9 / M2: the Security Score re-reads the saved setting after
    // every attempt (saved or rolled back), so it never shows a stale value.
    if (mounted) setState(() => _settingsRevision++);
  }

  Future<void> _applyGrace(Duration period) async {
    final int previousSeconds = _graceSeconds ?? 0;
    final int seconds = period.isNegative ? 0 : period.inSeconds;
    setState(() => _graceSeconds = seconds); // optimistic
    final AppContainer? container = AppScope.read(context);
    if (container == null) {
      setState(() => _graceSeconds = previousSeconds);
      return;
    }
    final result = await container.lockSettings.setGracePeriod(
      Duration(seconds: seconds),
    );
    if (!mounted) {
      return;
    }
    if (result.isFailure) {
      setState(() => _graceSeconds = previousSeconds);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(SecurityScreen.couldNotSaveMessage)),
      );
      return;
    }
    // Runtime and persisted policy advance together. A failed disk write
    // must not silently activate a grace period that disappears on restart.
    final Duration applied = Duration(seconds: seconds);
    container.accessController.setGracePeriod(applied);
    final nativeResult = await container.watcher.setGracePeriod(applied);
    if (!mounted) {
      return;
    }
    if (nativeResult.isFailure) {
      // Native early enforcement and Dart policy must never silently differ.
      final Duration previous = Duration(seconds: previousSeconds);
      container.accessController.setGracePeriod(previous);
      await container.lockSettings.setGracePeriod(previous);
      if (!mounted) {
        return;
      }
      setState(() => _graceSeconds = previousSeconds);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(SecurityScreen.couldNotSaveMessage)),
      );
    }
  }

  // -- biometric (Phase 2J) -------------------------------------------------

  Future<void> _onBiometricTap() async {
    if (_biometricBusy) {
      return;
    }
    _biometricBusy = true;
    try {
      await _toggleBiometric();
    } finally {
      _biometricBusy = false;
    }
  }

  Future<void> _toggleBiometric() async {
    final container = AppScope.read(context);
    if (container == null) {
      return;
    }
    final auth = container.auth;
    final service = container.biometrics;

    if (_biometricEnrolled) {
      final Result<void> disabled =
          await auth.updateBiometricOptions(null); // disable
      if (!mounted) {
        return;
      }
      if (disabled.isFailure) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(SecurityScreen.couldNotSaveMessage)),
        );
        return;
      }
      // Phase 18 / M1F (F18-3): biometric unlock is off (confirmed saved),
      // so its Keystore binding key is removed (best effort; re-enabling
      // creates a new one after PIN/pattern verification).
      if (service is BiometricBinding) {
        unawaited((service as BiometricBinding).deleteKey());
      }
      setState(() => _biometricEnrolled = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Biometric unlock disabled.')),
      );
      return;
    }

    // H-3 enablement (shared with onboarding, Phase 15 / M1): credential
    // present, strong biometric enrolled, PRIMARY app credential verified
    // (no CR-3 grant), fresh re-check before saving, biometric-only options.
    final BiometricEnableOutcome outcome = await enableBiometricUnlock(
      auth: auth,
      service: service,
      verifyPrimary: () async {
        final AppCredentialVerificationResult verification =
            await verifyPrimaryAppCredential(Navigator.of(context), auth);
        return verification.isVerified ? verification.method : null;
      },
      stillActive: () => mounted,
    );
    if (!mounted) {
      return;
    }
    switch (outcome) {
      case BiometricEnableOutcome.aborted:
        return;
      case BiometricEnableOutcome.storageUnavailable:
        _showBiometricMessage(SecureStorageUnavailableText.message);
      case BiometricEnableOutcome.noCredential:
        _showBiometricMessage('Set up a PIN or pattern first.');
      case BiometricEnableOutcome.unsupported:
        _showBiometricMessage(SecurityScreen.biometricUnavailableMessage);
      case BiometricEnableOutcome.notEnrolled:
        _showBiometricMessage(SecurityScreen.biometricNotEnrolledMessage);
      case BiometricEnableOutcome.notVerified:
        _showBiometricMessage(SecurityScreen.biometricNotEnabledMessage);
      case BiometricEnableOutcome.couldNotSave:
        _showBiometricMessage(SecurityScreen.couldNotSaveMessage);
      case BiometricEnableOutcome.enabled:
        setState(() => _biometricEnrolled = true);
        _showBiometricMessage('Biometric unlock enabled ✓');
    }
  }

  void _showBiometricMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Widget page = _selectedCategory == null
        ? _buildLanding()
        : _buildCategoryPage(_selectedCategory!);
    return PopScope<Object?>(
      canPop: _selectedCategory == null,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop && _selectedCategory != null) {
          setState(() => _selectedCategory = null);
        }
      },
      child: page,
    );
  }

  Widget _buildLanding() {
    final ThemeData theme = Theme.of(context);
    final List<(_SecurityCategory, String, String, IconData, DsIconTone)> items =
        <(_SecurityCategory, String, String, IconData, DsIconTone)>[
      (
        _SecurityCategory.authentication,
        'Authentication',
        !_statusLoaded
            ? 'PIN, pattern and biometrics'
            : _credentialUnavailable
                ? 'Credential status unavailable'
                : (_hasPin || _hasPattern
                    ? 'Unlock methods configured'
                    : 'Choose an unlock method'),
        Icons.fingerprint,
        DsIconTone.blue,
      ),
      (
        _SecurityCategory.permissions,
        'Protection & Permissions',
        !_capabilitiesLoaded
            ? 'Review required access'
            : !_accessibilityReadable || !_overlayReadable
                ? 'Permission status unavailable'
                : _hasRevokedCapability
                    ? 'Action needed'
                    : (_accessibilityEnabled && _overlayGranted
                        ? 'Required permissions enabled'
                        : 'Complete permission setup'),
        Icons.verified_user_outlined,
        DsIconTone.mint,
      ),
      (
        _SecurityCategory.relock,
        'Re-lock Settings',
        _graceSummary,
        Icons.timer_outlined,
        DsIconTone.lavender,
      ),
      (
        _SecurityCategory.intruder,
        'Intruder Protection',
        !_intruderLoaded
            ? 'Loading settings'
            : !_intruderWritable
                ? 'Settings unavailable'
                : _intruderPhoto || _intruderAlarm
                    ? 'Intruder response enabled'
                    : 'Off',
        Icons.photo_camera_outlined,
        DsIconTone.amber,
      ),
      (
        _SecurityCategory.notifications,
        'Notification Privacy',
        'Manage protected-app alerts',
        Icons.notifications_off_outlined,
        DsIconTone.blue,
      ),
      (
        _SecurityCategory.activity,
        'Security Activity',
        'Health, recommendations and history',
        Icons.timeline_outlined,
        DsIconTone.mint,
      ),
    ];

    return SafeArea(
      child: ListView(
        padding: DsInsets.screen,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Security',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: DsSpacing.xxs),
                    Text(
                      'Manage protection for your apps.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: context.dsColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: DsSpacing.sm),
              const _SecurityShieldArt(),
            ],
          ),
          const SizedBox(height: DsSpacing.sm),
          if (_credentialUnavailable) ...<Widget>[
            const SecureStorageUnavailableBanner(),
            const SizedBox(height: DsSpacing.sm),
          ],
          SecurityCenterSection(
            isActive: widget.isActive,
            onNavigate: widget.onNavigate,
            settingsRevision: _settingsRevision,
            compactOverview: true,
            onOpenActivity: () => _openCategory(_SecurityCategory.activity),
          ),
          const SizedBox(height: DsSpacing.sm),
          DsCard(
            key: const Key('security_category_group'),
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                for (int index = 0; index < items.length; index++) ...<Widget>[
                  _SecurityCategoryRow(
                    title: items[index].$2,
                    subtitle: items[index].$3,
                    icon: items[index].$4,
                    tone: items[index].$5,
                    onTap: () => _openCategory(items[index].$1),
                  ),
                  if (index != items.length - 1)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 68),
                      child: Divider(
                        height: 1,
                        thickness: 1,
                        color: context.dsColors.border.withValues(alpha: 0.7),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _openCategory(_SecurityCategory category) {
    if (category == _SecurityCategory.notifications) {
      unawaited(_openNotificationPrivacy());
      return;
    }
    setState(() => _selectedCategory = category);
  }

  Widget _buildCategoryPage(_SecurityCategory category) {
    final ThemeData theme = Theme.of(context);
    final DsPalette palette = context.dsColors;
    final List<Widget> content = switch (category) {
      _SecurityCategory.authentication => <Widget>[
          Text(
            'Choose how you unlock protected apps.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: palette.textSecondary,
            ),
          ),
          if (_credentialUnavailable) const SecureStorageUnavailableBanner(),
          _card(<Widget>[
            SecurityStatusItem(
              icon: Icons.lock_outline,
              iconTone: DsIconTone.mint,
              title: _hasPin
                  ? SecurityScreen.changePinTitle
                  : SecurityScreen.setPinTitle,
              subtitle: 'Manage your unlock PIN.',
              level: _hasPin ? SecurityLevel.secured : SecurityLevel.notSet,
              statusLabel: _hasPin ? 'Set' : 'Not set',
              onTap: _onPinTap,
            ),
            const Divider(height: 1),
            SecurityStatusItem(
              icon: Icons.gesture,
              iconTone: DsIconTone.blue,
              title: _hasPattern
                  ? SecurityScreen.changePatternTitle
                  : SecurityScreen.setPatternTitle,
              subtitle: 'Use a pattern to unlock apps.',
              level: _hasPattern
                  ? SecurityLevel.secured
                  : SecurityLevel.notSet,
              statusLabel: _hasPattern ? 'Set' : 'Not set',
              onTap: _onPatternTap,
            ),
            const Divider(height: 1),
            _SwitchRow(
              icon: Icons.visibility_outlined,
              tone: DsIconTone.mint,
              title: SecurityScreen.patternVisibilityTitle,
              subtitle: SecurityScreen.patternVisibilitySubtitle,
              value: _patternVisible ?? true,
              onChanged:
                  _patternVisible == null ? null : _setPatternVisible,
            ),
            const Divider(height: 1),
            _SwitchRow(
              icon: Icons.shuffle,
              tone: DsIconTone.lavender,
              title: SecurityScreen.randomizedTitle,
              subtitle: SecurityScreen.randomizedSubtitle,
              value: _randomized ?? false,
              onChanged: _randomized == null ? null : _setRandomized,
            ),
            const Divider(height: 1),
            SecurityStatusItem(
              icon: Icons.fingerprint,
              iconTone: DsIconTone.lavender,
              title: 'Biometric unlock',
              subtitle: 'Unlock with supported biometrics.',
              level: _biometricEnrolled
                  ? SecurityLevel.secured
                  : SecurityLevel.notSet,
              statusLabel: _biometricEnrolled ? 'Enabled' : 'Set up',
              onTap: _onBiometricTap,
            ),
          ]),
        ],
      _SecurityCategory.permissions => <Widget>[
          Text(
            'Allow these permissions for reliable protection.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: palette.textSecondary,
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              key: const Key('permission_readiness_button'),
              onPressed: _onPermissionSetupTap,
              icon: const Icon(Icons.checklist_outlined, size: 18),
              label: const Text('Permission readiness'),
            ),
          ),
          _PermissionCard(
            key: const ValueKey<String>('permission_accessibility_card'),
            icon: Icons.accessibility_new,
            tone: DsIconTone.amber,
            title: 'Accessibility service',
            subtitle: 'Detect when protected apps open.',
            classification: 'Required',
            status: !_capabilitiesLoaded
                ? 'Checking'
                : !_accessibilityReadable
                    ? 'Unknown'
                    : _accessibilityEnabled
                        ? 'Enabled'
                        : 'Not enabled',
            level: !_capabilitiesLoaded || !_accessibilityReadable
                ? SecurityLevel.atRisk
                : _accessibilityEnabled
                    ? SecurityLevel.secured
                    : SecurityLevel.atRisk,
            actionLabel: !_capabilitiesLoaded
                ? 'Checking'
                : !_accessibilityReadable
                    ? 'Review status'
                    : _accessibilityEnabled
                        ? 'Manage'
                        : 'Enable now',
            onAction: _capabilitiesLoaded ? _onAccessibilityTap : null,
            onTap: _onAccessibilityTap,
          ),
          _PermissionCard(
            key: const ValueKey<String>('permission_overlay_card'),
            icon: Icons.layers_outlined,
            tone: DsIconTone.lavender,
            title: 'Background lock shield',
            subtitle: 'Hide app content before unlocking; cover app hand-off.',
            classification: 'Required',
            status: !_capabilitiesLoaded
                ? 'Checking'
                : !_overlayReadable
                    ? 'Unknown'
                    : _overlayGranted
                        ? 'Enabled'
                        : 'Not enabled',
            level: !_capabilitiesLoaded || !_overlayReadable
                ? SecurityLevel.atRisk
                : _overlayGranted
                    ? SecurityLevel.secured
                    : SecurityLevel.atRisk,
            actionLabel: !_capabilitiesLoaded
                ? 'Checking'
                : !_overlayReadable
                    ? 'Review status'
                    : _overlayGranted
                        ? 'Manage'
                        : 'Enable now',
            onAction: _capabilitiesLoaded ? _onOverlayTap : null,
            onTap: _onOverlayTap,
          ),
          _PermissionCard(
            key: const ValueKey<String>('permission_usage_card'),
            icon: Icons.insights_outlined,
            tone: DsIconTone.blue,
            title: 'Usage access',
            subtitle: 'Backup detection when Accessibility is off.',
            classification: 'Recommended',
            status: !_capabilitiesLoaded
                ? 'Checking'
                : !_usageAccessReadable
                    ? 'Unknown'
                    : _usageAccessGranted
                        ? 'Enabled'
                        : 'Not enabled',
            level: !_capabilitiesLoaded || !_usageAccessReadable
                ? SecurityLevel.atRisk
                : _usageAccessGranted
                    ? SecurityLevel.secured
                    : SecurityLevel.notSet,
            actionLabel: !_capabilitiesLoaded
                ? 'Checking'
                : !_usageAccessReadable
                    ? 'Review status'
                    : _usageAccessGranted
                        ? 'Manage'
                        : 'Grant access',
            onAction: _capabilitiesLoaded ? _onUsageAccessTap : null,
            onTap: _onUsageAccessTap,
          ),
          if (_hasRevokedCapability)
            Padding(
              padding: const EdgeInsets.only(top: DsSpacing.xs),
              child: Text(
                'A previously granted permission is missing. Restore it to '
                'keep protection working.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.warning,
                ),
              ),
            ),
        ],
      _SecurityCategory.relock => <Widget>[
          Text(
            'Choose when a protected app locks again.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: palette.textSecondary,
            ),
          ),
          DsCard(
            key: const Key('grace_selector'),
            padding: const EdgeInsets.all(DsSpacing.xs),
            child: Column(
              children: <Widget>[
                for (int index = 0; index < graceOptions.length; index++) ...<Widget>[
                  _GraceOptionRow(
                    key: ValueKey<String>('grace_option_$index'),
                    label: graceOptions[index].$1,
                    description: switch (index) {
                      0 => 'As soon as you leave the app.',
                      1 => 'Re-lock after 30 seconds.',
                      2 => 'Re-lock after 1 minute.',
                      _ => 'Re-lock after 5 minutes.',
                    },
                    value: graceOptions[index].$2,
                    selected: _graceIndex == index,
                    onSelected: _setGrace,
                  ),
                  if (index != graceOptions.length - 1)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: palette.border.withValues(alpha: 0.7),
                    ),
                ],
              ],
            ),
          ),
          Container(
            key: const Key('grace_screen_off_note'),
            padding: const EdgeInsets.all(DsSpacing.md),
            decoration: BoxDecoration(
              color: palette.mint,
              borderRadius: BorderRadius.circular(DsRadii.lg),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(Icons.info_outline, color: palette.primary, size: 20),
                const SizedBox(width: DsSpacing.sm),
                Expanded(
                  child: Text(
                    'Turning off the screen always locks protected apps '
                    'immediately.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: palette.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      _SecurityCategory.intruder => <Widget>[
          DsCard(
            key: const Key('intruder_protection_intro'),
            padding: DsInsets.cardCompact,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                DsIconBadge(
                  icon: Icons.shield_moon_outlined,
                  tone: DsIconTone.amber,
                ),
                const SizedBox(width: DsSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Intruder response',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: DsSpacing.xxs),
                      Text(
                        'Choose whether to capture an encrypted photo or play the alarm after repeated wrong attempts.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: palette.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (!_intruderLoaded)
            const ListTile(
              leading: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              title: Text('Loading intruder settings'),
            )
          else if (!_intruderWritable)
            const ListTile(
              leading: Icon(Icons.warning_amber_rounded),
              title: Text('Intruder settings unavailable'),
              subtitle: Text(SecurityScreen.intruderUnavailableMessage),
            ),
          _card(<Widget>[
            _SwitchRow(
              key: const ValueKey<String>('intruder_photo_switch'),
              icon: Icons.photo_camera_outlined,
              title: SecurityScreen.intruderPhotoTitle,
              subtitle: SecurityScreen.intruderPhotoSubtitle,
              value: _intruderPhoto,
              onChanged: !_intruderWritable || _intruderBusy
                  ? null
                  : (bool value) =>
                      _setIntruderOption(photo: true, value: value),
            ),
            const Divider(height: 1),
            _SwitchRow(
              key: const ValueKey<String>('intruder_alarm_switch'),
              icon: Icons.campaign_outlined,
              title: SecurityScreen.intruderAlarmTitle,
              subtitle: SecurityScreen.intruderAlarmSubtitle,
              value: _intruderAlarm,
              onChanged: !_intruderWritable || _intruderBusy
                  ? null
                  : (bool value) =>
                      _setIntruderOption(photo: false, value: value),
            ),
            const Divider(height: 1),
            ListTile(
              key: const ValueKey<String>('intruder_settings_row'),
              leading: const Icon(Icons.tune),
              title: const Text('Trigger threshold & photos'),
              subtitle: const Text(SecurityScreen.intruderSettingsSubtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: _intruderBusy ? null : _openIntruderSettings,
            ),
          ]),
          const SizedBox(height: DsSpacing.xs),
          Text(
            'Photo capture requires owner verification, explicit consent and '
            'camera permission. Photos are encrypted, stored on this device, '
            'and retained for 30 days.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: palette.textSecondary,
            ),
          ),
        ],
      _SecurityCategory.notifications => <Widget>[
          _card(<Widget>[
            ListTile(
              leading: const Icon(Icons.notifications_off_outlined),
              title: const Text(NotificationPrivacyText.title),
              subtitle: const Text(NotificationPrivacyText.rowSubtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: _openNotificationPrivacy,
            ),
          ]),
        ],
      _SecurityCategory.activity => <Widget>[
          SecurityCenterSection(
            isActive: widget.isActive,
            onNavigate: widget.onNavigate,
            settingsRevision: _settingsRevision,
            onShowSetting: (SecurityCenterTarget target) =>
                unawaited(_showSetting(target)),
          ),
          const SizedBox(height: DsSpacing.sm),
          _card(<Widget>[
            ListTile(
              key: const ValueKey<String>('security_timeline_row'),
              leading: const Icon(Icons.timeline_outlined),
              title: const Text(SecurityTimelineText.rowTitle),
              subtitle: const Text(SecurityTimelineText.rowSubtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: _openSecurityTimeline,
            ),
          ]),
        ],
    };
    final String title = switch (category) {
      _SecurityCategory.authentication => 'Authentication',
      _SecurityCategory.permissions => 'Protection & Permissions',
      _SecurityCategory.relock => 'Re-lock Settings',
      _SecurityCategory.intruder => 'Intruder Protection',
      _SecurityCategory.notifications => 'Notification Privacy',
      _SecurityCategory.activity => 'Security Activity',
    };
    return SafeArea(
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              DsSpacing.sm,
              DsSpacing.xs,
              DsSpacing.lg,
              DsSpacing.xs,
            ),
            child: Row(
              children: <Widget>[
                IconButton(
                  tooltip: 'Back to Security',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => setState(() => _selectedCategory = null),
                ),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleLarge,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: DsInsets.screen,
              children: content
                  .map(
                    (Widget child) => Padding(
                      padding: const EdgeInsets.only(bottom: DsSpacing.md),
                      child: child,
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(List<Widget> children) => DsCard(
        padding: const EdgeInsets.symmetric(vertical: DsSpacing.xs),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      );

}


enum _SecurityCategory {
  authentication,
  permissions,
  relock,
  intruder,
  notifications,
  activity,
}

class _SecurityShieldArt extends StatelessWidget {
  const _SecurityShieldArt();

  @override
  Widget build(BuildContext context) {
    final DsPalette palette = context.dsColors;
    return ExcludeSemantics(
      child: Container(
        width: 68,
        height: 68,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: palette.mint,
        ),
        child: Center(
          child: Icon(
            Icons.shield_outlined,
            size: 42,
            color: palette.primary,
          ),
        ),
      ),
    );
  }
}

class _SecurityCategoryRow extends StatelessWidget {
  const _SecurityCategoryRow({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.tone,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final DsIconTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DsPalette palette = context.dsColors;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: DsSpacing.md,
          vertical: DsSpacing.sm,
        ),
        child: Row(
          children: <Widget>[
            DsIconBadge(icon: icon, tone: tone, size: 40, iconSize: 21),
            const SizedBox(width: DsSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: DsSpacing.xxs),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: DsSpacing.xs),
            Icon(Icons.chevron_right, color: palette.textSecondary),
          ],
        ),
      ),
    );
  }
}

class _PermissionCard extends StatelessWidget {
  const _PermissionCard({
    super.key,
    required this.icon,
    required this.tone,
    required this.title,
    required this.subtitle,
    required this.classification,
    required this.status,
    required this.level,
    required this.actionLabel,
    required this.onAction,
    required this.onTap,
  });

  final IconData icon;
  final DsIconTone tone;
  final String title;
  final String subtitle;
  final String classification;
  final String status;
  final SecurityLevel level;
  final String actionLabel;
  final VoidCallback? onAction;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final DsTone classificationTone = classification == 'Required'
        ? DsTone.warning
        : DsTone.info;
    final DsPalette palette = context.dsColors;
    return DsCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SecurityStatusItem(
            icon: icon,
            iconTone: tone,
            compact: true,
            title: title,
            subtitle: subtitle,
            level: level,
            statusLabel: status,
            onTap: onTap,
          ),
          Divider(
            height: 1,
            thickness: 1,
            indent: 68,
            color: palette.border.withValues(alpha: 0.7),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: 56,
              end: DsSpacing.md,
              top: 0,
              bottom: 0,
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: DsSpacing.sm,
              runSpacing: DsSpacing.xs,
              children: <Widget>[
                DsStatusPill(
                  label: classification,
                  tone: classificationTone,
                  showDot: false,
                ),
                DsButton(
                  label: actionLabel,
                  variant: DsButtonVariant.ghost,
                  size: DsButtonSize.medium,
                  onPressed: onAction,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GraceOptionRow extends StatelessWidget {
  const _GraceOptionRow({
    super.key,
    required this.label,
    required this.description,
    required this.value,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final String description;
  final Duration value;
  final bool selected;
  final ValueChanged<Duration> onSelected;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DsPalette palette = context.dsColors;
    return Semantics(
      label: '$label. $description',
      inMutuallyExclusiveGroup: true,
      selected: selected,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(DsRadii.md),
        onTap: () => onSelected(value),
        child: Container(
          constraints: const BoxConstraints(minHeight: 68),
          padding: const EdgeInsetsDirectional.only(
            start: DsSpacing.xs,
            end: DsSpacing.md,
            top: DsSpacing.sm,
            bottom: DsSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: selected ? palette.mint : Colors.transparent,
            borderRadius: BorderRadius.circular(DsRadii.md),
          ),
          child: Row(
            children: <Widget>[
              ExcludeSemantics(
                child: Radio<Duration>(
                  value: value,
                  groupValue: selected ? value : null,
                  activeColor: palette.primary,
                  onChanged: (_) => onSelected(value),
                ),
              ),
              const SizedBox(width: DsSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Text(
                      label,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: DsSpacing.xxs),
                    Text(
                      description,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Control row with a trailing [Switch] (used for live security options).
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    super.key,
    required this.icon,
    this.tone = DsIconTone.brand,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final DsIconTone tone;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DsPalette palette = context.dsColors;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: DsSpacing.lg,
        vertical: DsSpacing.sm + 2,
      ),
      child: Row(
        children: <Widget>[
          DsIconBadge(icon: icon, tone: tone, size: 40, iconSize: 20),
          const SizedBox(width: DsSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: DsSpacing.sm),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: palette.primary,
          ),
        ],
      ),
    );
  }
}
