// Phase 12 / Milestone 3 — Intruder Settings (PRD: "Allow configuration").
//
// Owner configuration of the failure threshold plus status of the M2
// opt-ins (photo / alarm switches stay on the Security screen, where the
// consent flow lives), camera-permission status (QUERY ONLY — this screen
// never requests a permission), evidence storage and retention info
// (count / size only, no decryption of images), the owner-only evidence
// viewer and clear-all. Every change requires a FRESH primary PIN/pattern
// verification plus a fresh credential status re-check; values shown are
// always the persisted ones re-read after a write. Nothing here touches
// the credential document, attempt counters, cooldown or lockout.

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_container.dart';
import '../../../design_system/design_system.dart';
import '../../../security/credentials/auth_type.dart';
import '../../../security/history/history_retention_service.dart';
import '../../../security/intruder/intruder_defense_settings.dart';
import '../../../security/intruder/intruder_evidence_service.dart';
import '../../../security/intruder/intruder_evidence_store.dart';
import 'intruder_evidence_screen.dart';
import 'intruder_owner_verification.dart';

const String intruderSettingsRouteName = '/security/intruder';

abstract final class IntruderSettingsText {
  static const String title = 'Intruder settings';
  static const String thresholdTitle = 'Trigger after';
  static const String notChanged =
      'Not changed. Verify with your app PIN or pattern to change this.';
  static const String couldNotSave = 'Couldn\'t save. Nothing was changed.';
  static const String unavailable =
      'Intruder protection settings could not be read on this device.';
  static const String retention =
      'Up to 10 photos and 2.5 MB, each kept for 30 days; the oldest is '
      'removed first. Photos are encrypted and never leave this device.';
  static const String safety =
      'Changing these settings or deleting photos never resets attempt '
      'counters or lock-out timers. Lock-outs always end after at most 10 '
      'minutes.';
  // Batch 5: history retention.
  static const String historyRetentionTitle = 'Keep security history for';
  static const String historyRetentionNote =
      'Applies to failed unlock attempts and security events. Older events '
      'are removed automatically and the timeline notes it. Intruder photos '
      'keep their own 30-day limit.';
  static const String historyRetentionInvalid =
      'The saved history period could not be read, so 30 days is used. '
      'Choose a period to fix this.';
  static const String shortenTitle = 'Keep history for less time?';
  static String shortenBody(int days) =>
      'Events older than $days days will be deleted now.';
  static String historyRetentionLabel(int days) => '$days days';
  static const String switchesHint =
      'Turn intruder photo and alarm on or off on the Security screen.';
}

String thresholdLabel(int n) =>
    n == 1 ? '1 wrong attempt' : '$n wrong attempts';

class IntruderSettingsScreen extends StatefulWidget {
  const IntruderSettingsScreen({super.key, required this.container});

  final AppContainer container;

  @override
  State<IntruderSettingsScreen> createState() => _IntruderSettingsScreenState();
}

class _IntruderSettingsScreenState extends State<IntruderSettingsScreen>
    with WidgetsBindingObserver {
  IntruderSettingsRead? _settings;
  CameraPermissionState? _permission;
  bool _permissionUnknown = false;
  EvidenceSummary? _summary;
  bool _busy = false;
  int _loadOp = 0;

  AppContainer get _c => widget.container;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The owner may have revoked the camera permission in system settings.
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load() async {
    final int op = ++_loadOp;
    final IntruderSettingsRead settings =
        await _c.intruderDefenseSettings.read();
    CameraPermissionState? permission;
    bool unknown = false;
    try {
      permission = await _c.intruderEvidenceService.cameraPermission();
    } catch (_) {
      unknown = true;
    }
    final EvidenceSummary summary = await _c.intruderEvidence.summary();
    if (!mounted || op != _loadOp) return;
    setState(() {
      _settings = settings;
      _permission = permission;
      _permissionUnknown = unknown;
      _summary = summary;
    });
  }

  void _say(String msg) {
    final ScaffoldMessengerState? m = ScaffoldMessenger.maybeOf(context);
    m?.hideCurrentSnackBar();
    m?.showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _setThreshold(int? value) async {
    final IntruderSettingsRead? current = _settings;
    if (value == null ||
        _busy ||
        current == null ||
        !current.writable ||
        value == current.settings.threshold) {
      return;
    }
    setState(() => _busy = true);
    try {
      final AuthType? method =
          await verifyIntruderOwner(Navigator.of(context), _c.auth);
      if (!mounted) return;
      if (method == null) {
        _say(IntruderSettingsText.notChanged);
        return;
      }
      final IntruderDefenseSettings? saved = await _c.intruderDefenseSettings
          .update((IntruderDefenseSettings s) => s.copyWith(threshold: value));
      if (!mounted) return;
      if (saved == null) _say(IntruderSettingsText.couldNotSave);
      // A threshold-only change never aborts a pending capture or alarm;
      // the coordinator reads the new value for the next event.
    } finally {
      if (mounted) setState(() => _busy = false);
      if (mounted) await _load(); // always show the persisted value
    }
  }

  /// Batch 5: confirm (when shortening), then a FRESH owner verification,
  /// then the serialized settings update and its application.
  Future<void> _setHistoryRetention(int? value) async {
    final IntruderSettingsRead? current = _settings;
    if (value == null ||
        _busy ||
        current == null ||
        !current.writable ||
        (value == current.settings.historyRetentionDays &&
            !current.settings.retentionInvalid)) {
      return;
    }
    setState(() => _busy = true);
    try {
      final bool shortening = value < current.settings.historyRetentionDays;
      if (shortening) {
        final bool? ok = await showDialog<bool>(
          context: context,
          builder: (BuildContext ctx) => AlertDialog(
            title: const Text(IntruderSettingsText.shortenTitle),
            content: Text(IntruderSettingsText.shortenBody(value)),
            actions: <Widget>[
              TextButton(
                key: const Key('history_retention_shorten_cancel'),
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              TextButton(
                key: const Key('history_retention_shorten_confirm'),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Delete older events'),
              ),
            ],
          ),
        );
        if (!mounted) return;
        if (ok != true) {
          _say(IntruderSettingsText.notChanged);
          return;
        }
      }
      final AuthType? method =
          await verifyIntruderOwner(Navigator.of(context), _c.auth);
      if (!mounted) return;
      if (method == null) {
        _say(IntruderSettingsText.notChanged);
        return;
      }
      final RetentionChangeOutcome r = await _c.historyRetention.change(
        value,
        stillValid: () => mounted,
        shorteningConfirmed: shortening,
      );
      if (!mounted) return;
      switch (r) {
        case RetentionChangeOutcome.changed:
        case RetentionChangeOutcome.unchanged:
          break;
        case RetentionChangeOutcome.needsConfirmation:
        case RetentionChangeOutcome.cancelled:
          _say(IntruderSettingsText.notChanged);
        case RetentionChangeOutcome.refused:
        case RetentionChangeOutcome.failed:
          _say(IntruderSettingsText.couldNotSave);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      if (mounted) await _load(); // always show the persisted value
    }
  }

  Future<void> _viewEvidence() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bool opened = await openIntruderEvidence(context, _c);
      if (!mounted) return;
      if (!opened) _say(IntruderEvidenceText.notVerified);
    } finally {
      if (mounted) setState(() => _busy = false);
      if (mounted) await _load();
    }
  }

  Future<void> _clearAll() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final EvidenceClearResult? r =
          await clearAllIntruderEvidence(context, _c);
      if (!mounted) return;
      _say(switch (r) {
        null => IntruderEvidenceText.notDeleted,
        EvidenceClearResult.cleared => IntruderEvidenceText.clearedAll,
        EvidenceClearResult.unsupportedSchema =>
          IntruderEvidenceText.unsupported,
        EvidenceClearResult.cancelled ||
        EvidenceClearResult.storageFailed =>
          IntruderEvidenceText.deleteFailed,
      });
    } finally {
      if (mounted) setState(() => _busy = false);
      if (mounted) await _load();
    }
  }

  String _permissionText() {
    if (_permissionUnknown) return 'Unknown';
    return switch (_permission) {
      CameraPermissionState.granted => 'Allowed',
      CameraPermissionState.denied => 'Not allowed',
      CameraPermissionState.unavailable => 'No front camera',
      null => '…',
    };
  }

  String _storageText(EvidenceSummary s) => switch (s.health) {
        EvidenceIndexHealth.unsupported => IntruderEvidenceText.unsupported,
        EvidenceIndexHealth.unreadable => IntruderEvidenceText.unreadable,
        EvidenceIndexHealth.ok => s.count == 0
            ? 'No photos stored'
            : '${s.count} ${s.count == 1 ? 'photo' : 'photos'} · '
                '${(s.totalBytes / 1024).toStringAsFixed(0)} KB',
      };

  Future<int?> _selectSetting({
    required String title,
    required int selected,
    required List<int> values,
    required String Function(int) label,
    required String keyPrefix,
  }) =>
      showModalBottomSheet<int>(
        context: context,
        builder: (BuildContext context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  DsSpacing.lg,
                  DsSpacing.md,
                  DsSpacing.lg,
                  DsSpacing.xs,
                ),
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              for (final int value in values)
                RadioListTile<int>(
                  key: Key('${keyPrefix}_$value'),
                  value: value,
                  groupValue: selected,
                  title: Text(label(value)),
                  onChanged: (int? next) => Navigator.of(context).pop(next),
                ),
            ],
          ),
        ),
      );

  Future<void> _chooseThreshold(int current) async {
    final int? value = await _selectSetting(
      title: IntruderSettingsText.thresholdTitle,
      selected: current,
      values: <int>[
        for (int n = IntruderDefenseSettings.minThreshold;
            n <= IntruderDefenseSettings.maxThreshold;
            n++)
          n,
      ],
      label: thresholdLabel,
      keyPrefix: 'intruder_threshold',
    );
    if (value != null && mounted) await _setThreshold(value);
  }

  Future<void> _chooseHistoryRetention(int current) async {
    final int? value = await _selectSetting(
      title: IntruderSettingsText.historyRetentionTitle,
      selected: current,
      values: IntruderDefenseSettings.historyRetentionChoices,
      label: IntruderSettingsText.historyRetentionLabel,
      keyPrefix: 'history_retention',
    );
    if (value != null && mounted) await _setHistoryRetention(value);
  }

  @override
  Widget build(BuildContext context) {
    final IntruderSettingsRead? read = _settings;
    final EvidenceSummary? summary = _summary;
    final bool writable = read?.writable ?? false;
    final IntruderDefenseSettings settings =
        read?.settings ?? IntruderDefenseSettings.disabled;
    final bool canManage =
        !_busy && summary != null && summary.health == EvidenceIndexHealth.ok;
    final ThemeData theme = Theme.of(context);
    final DsPalette palette = context.dsColors;
    return Scaffold(
      appBar: AppBar(title: const Text(IntruderSettingsText.title)),
      body: read == null || summary == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                DsSpacing.lg,
                DsSpacing.xs,
                DsSpacing.lg,
                DsSpacing.lg,
              ),
              children: <Widget>[
                DsCard(
                  key: const Key('intruder_settings_intro'),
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
                              'Intruder protection',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: DsSpacing.xxs),
                            Text(
                              'Review the trigger, camera access and encrypted photo storage.',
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
                if (!writable)
                  DsCard(
                    color: palette.warning.withValues(alpha: 0.08),
                    child: const Text(IntruderSettingsText.unavailable),
                  ),
                DsCard(
                  key: const Key('intruder_status_permission'),
                  padding: DsInsets.cardCompact,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: DsIconBadge(
                      icon: Icons.camera_alt_outlined,
                      tone: _permission == CameraPermissionState.granted
                          ? DsIconTone.mint
                          : DsIconTone.amber,
                    ),
                    title: const Text('Camera permission'),
                    subtitle: Text(_permissionText()),
                    trailing: Icon(
                      _permission == CameraPermissionState.granted
                          ? Icons.check_circle_outline
                          : Icons.info_outline,
                      color: _permission == CameraPermissionState.granted
                          ? palette.success
                          : palette.warning,
                    ),
                  ),
                ),
                DsCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: <Widget>[
                      ListTile(
                        key: const Key('intruder_threshold_row'),
                        leading: const Icon(Icons.password_outlined),
                        title: const Text('Wrong-attempt threshold'),
                        subtitle: Text(thresholdLabel(settings.threshold)),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: writable && !_busy
                            ? () => _chooseThreshold(settings.threshold)
                            : null,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        key: const Key('history_retention_row'),
                        leading: const Icon(Icons.history_outlined),
                        title: const Text('Security history retention'),
                        subtitle: Text(IntruderSettingsText.historyRetentionLabel(
                            settings.historyRetentionDays)),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: writable && !_busy
                            ? () => _chooseHistoryRetention(
                                settings.historyRetentionDays,
                              )
                            : null,
                      ),
                      if (settings.retentionInvalid)
                        const Padding(
                          padding: EdgeInsets.fromLTRB(
                            DsSpacing.md,
                            0,
                            DsSpacing.md,
                            DsSpacing.sm,
                          ),
                          child: Text(
                            IntruderSettingsText.historyRetentionInvalid,
                            key: Key('history_retention_invalid'),
                          ),
                        ),
                    ],
                  ),
                ),
                DsCard(
                  key: const Key('intruder_storage_card'),
                  padding: DsInsets.cardCompact,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          DsIconBadge(
                            icon: Icons.photo_library_outlined,
                            tone: DsIconTone.lavender,
                          ),
                          const SizedBox(width: DsSpacing.sm),
                          Expanded(
                            child: Text(
                              _storageText(summary),
                              key: const Key('intruder_storage_summary'),
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: DsSpacing.sm),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: DsButton(
                              key: const Key('intruder_view_evidence'),
                              label: 'View photos',
                              icon: Icons.photo_outlined,
                              variant: DsButtonVariant.secondary,
                              size: DsButtonSize.small,
                              onPressed: canManage ? _viewEvidence : null,
                            ),
                          ),
                          const SizedBox(width: DsSpacing.sm),
                          IconButton(
                            key: const Key('intruder_clear_all'),
                            tooltip: 'Delete all photos',
                            onPressed: canManage && summary.count > 0
                                ? _clearAll
                                : null,
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                      ExpansionTile(
                        key: const Key('intruder_privacy_storage_details'),
                        tilePadding: EdgeInsets.zero,
                        title: const Text('Privacy & storage details'),
                        children: <Widget>[
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              IntruderSettingsText.retention,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: palette.textSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(height: DsSpacing.sm),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              IntruderSettingsText.historyRetentionNote,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: palette.textSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(height: DsSpacing.sm),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              IntruderSettingsText.safety,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: palette.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

}
