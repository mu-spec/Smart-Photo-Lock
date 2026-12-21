import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_container.dart';
import '../../../app/app_scope.dart';
import '../../../app/router.dart';
import '../../../design_system/design_system.dart';
import '../../../protection/health/protection_health_engine.dart';
import '../../../services/watcher_service.dart';
import '../../../utilities/result.dart';
import 'health_presentation.dart';
import 'health_resume_trigger.dart';
import 'protection_health_controller.dart';

/// Result of a repair, judged ONLY from a fresh health report.
enum HealthRepairOutcome {
  /// A fresh, non-stale report no longer contains the issue.
  resolved,

  /// A fresh report still contains the issue.
  stillPresent,

  /// No fresh report (the check failed or was unavailable).
  unknown,
}

/// Phase 7 / M2 — Issue Details and Fix Protection.
///
/// Shows the overall state and every M1 issue in engine order (offline,
/// attention, advisory), each with its cause class and a repair the user
/// starts with a tap. Pops with a main-shell tab index when a repair lives
/// on another tab (Security / Apps).
///
/// Repairs never grant a permission, start an authorization, clear a
/// ticket or claim success: only a fresh health report can show "resolved".
/// Android Settings screens are opened, never changed. Phase 7 / M3: when
/// the app returns to the foreground with this screen on top, health is
/// refreshed once; after a Settings repair the outcome is judged from that
/// fresh check (never from the tap itself).
class ProtectionHealthScreen extends StatefulWidget {
  const ProtectionHealthScreen({super.key});

  static const String title = 'Protection status';
  static const String settingsOpenedNotice =
      'Android Settings opened. When you come back, Smart App Lock checks '
      'again. The status changes only after that fresh check.';
  static const String settingsFailedNotice =
      'Android could not open that screen. Open Android Settings, then Apps, '
      'then Smart App Lock.';
  static const String checkFailedNotice =
      'Could not check again. The status is unknown until a check succeeds.';
  static const String restartFailedNotice =
      'Protection could not be restarted.';

  /// Judges a repair from a fresh report: resolved only when the report is
  /// fresh (not stale), no longer lists the same issue code + component,
  /// AND that component was actually observed. Phase 7 / M3: an issue that
  /// merely became unobservable (for example the native health read failed
  /// on return from Settings) is `unknown`, never "resolved".
  static HealthRepairOutcome outcome(
    HealthIssue issue,
    ProtectionHealthReport? fresh,
  ) {
    if (fresh == null || fresh.stale) return HealthRepairOutcome.unknown;
    final bool present = fresh.issues.any(
      (HealthIssue i) => i.code == issue.code && i.component == issue.component,
    );
    if (present) return HealthRepairOutcome.stillPresent;
    final ComponentStatus? observed = fresh.components[issue.component];
    if (observed == null || observed == ComponentStatus.unknown) {
      return HealthRepairOutcome.unknown;
    }
    return HealthRepairOutcome.resolved;
  }

  @override
  State<ProtectionHealthScreen> createState() => _ProtectionHealthScreenState();
}

class _ProtectionHealthScreenState extends State<ProtectionHealthScreen> {
  ProtectionHealthController? _controller;
  AppContainer? _container;
  bool _busy = false;
  String? _notice;

  /// The issue whose Android Settings screen was opened; judged once from
  /// the fresh check made when the app returns (Phase 7 / M3).
  ({HealthIssue issue, String title})? _awaitingReturn;

  late final HealthResumeTrigger _resume =
      HealthResumeTrigger(onResumed: _onAppResumed);

  /// This screen is on top (not covered by a setup screen or a challenge).
  bool get _visible => mounted && (ModalRoute.isCurrentOf(context) ?? true);

  void _onAppResumed({required bool returned}) {
    if (!_visible) return;
    final ({HealthIssue issue, String title})? pending =
        returned && !_busy ? _awaitingReturn : null;
    if (pending == null) {
      unawaited(_controller?.refresh(afterChange: returned));
      return;
    }
    _awaitingReturn = null;
    unawaited(
      _run(() async {
        final ProtectionHealthReport? fresh = await _refresh();
        if (!mounted) return;
        _judge(pending.issue, pending.title, fresh);
      }),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    _container = AppScope.read(context);
    _controller = ProtectionHealthController(_container?.protectionHealth)
      ..addListener(_onChanged);
    _resume.attach();
    // The details screen became visible: one coalesced refresh.
    unawaited(_controller!.refresh());
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _resume.detach();
    _controller?.removeListener(_onChanged);
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _checkAgain() async {
    final ProtectionHealthController? controller = _controller;
    if (controller == null || _busy) return;
    setState(() => _notice = null);
    final ProtectionHealthReport? fresh =
        await controller.refresh(afterChange: true);
    if (!mounted) return;
    if (fresh == null && controller.available) {
      setState(() => _notice = ProtectionHealthScreen.checkFailedNotice);
    }
  }

  Future<void> _repair(HealthIssue issue, HealthRepairPlan plan) async {
    if (_busy) return;
    final String title = HealthPresentation.issue(issue).title;
    switch (plan.kind) {
      case HealthRepairKind.openTab:
        Navigator.of(context).pop<int>(plan.tab);
        return;
      case HealthRepairKind.checkAgain:
        await _run(() async => _judge(issue, title, await _refresh()));
        return;
      case HealthRepairKind.openSetupScreen:
        await _run(() async {
          // Existing setup screens disclose, open Settings and recheck on
          // their own; when they close, check health once.
          await Navigator.of(context).pushNamed<bool>(plan.route!);
          if (!mounted) return;
          _judge(issue, title, await _refresh());
        });
        return;
      case HealthRepairKind.openSystemSettings:
        await _run(() async {
          final WatcherService? watcher = _container?.watcher;
          final Result<bool>? opened = watcher == null
              ? null
              : await watcher.openProtectionSettings(plan.settingsTarget!);
          if (!mounted) return;
          final bool ok = opened?.valueOrNull == true;
          setState(() {
            _awaitingReturn = ok ? (issue: issue, title: title) : null;
            _notice = ok
                ? ProtectionHealthScreen.settingsOpenedNotice
                : ProtectionHealthScreen.settingsFailedNotice;
          });
        });
        return;
      case HealthRepairKind.restartProtection:
        await _run(() async {
          final AppContainer? container = _container;
          if (container == null) return;
          // The existing synchronization (as used by the Security and Apps
          // screens): configures native protection from the encrypted Dart
          // settings and starts the watcher if needed. One run per tap.
          final Result<Object?> sync =
              await container.protectionBootstrap.synchronize();
          if (!mounted) return;
          final ProtectionHealthReport? fresh = await _refresh();
          if (!mounted) return;
          _judge(
            issue,
            title,
            fresh,
            prefix: sync.isFailure
                ? '${ProtectionHealthScreen.restartFailedNotice} '
                : null,
          );
        });
        return;
      case HealthRepairKind.guidanceOnly:
        return;
    }
  }

  /// Repair checks always follow a possible change: never reuse a check
  /// that started before it.
  Future<ProtectionHealthReport?> _refresh() async => _controller == null
      ? null
      : await _controller!.refresh(afterChange: true);

  Future<void> _run(Future<void> Function() body) async {
    setState(() {
      _busy = true;
      _notice = null;
      _awaitingReturn = null;
    });
    try {
      await body();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _judge(
    HealthIssue issue,
    String title,
    ProtectionHealthReport? fresh, {
    String? prefix,
  }) {
    if (!mounted) return;
    final String text = switch (ProtectionHealthScreen.outcome(issue, fresh)) {
      HealthRepairOutcome.resolved =>
        'A fresh check no longer reports "$title".',
      HealthRepairOutcome.stillPresent => 'A fresh check still reports '
          '"$title".',
      HealthRepairOutcome.unknown => ProtectionHealthScreen.checkFailedNotice,
    };
    setState(() => _notice = '${prefix ?? ''}$text');
  }

  @override
  Widget build(BuildContext context) {
    final ProtectionHealthController? controller = _controller;
    final ProtectionHealthReport? report = controller?.report;
    final bool checking = controller?.checking ?? false;
    final HealthStatusView status = HealthPresentation.status(
      report,
      checking: checking,
      failed: controller?.failed ?? false,
    );
    final ThemeData theme = Theme.of(context);
    final DsPalette palette = context.dsColors;
    final List<HealthIssue> issues = report?.issues ?? const <HealthIssue>[];
    final List<HealthIssue> problems = issues
        .where((HealthIssue i) => i.severity != HealthIssueSeverity.advisory)
        .toList();
    final List<HealthIssue> advisories = issues
        .where((HealthIssue i) => i.severity == HealthIssueSeverity.advisory)
        .toList();
    final List<List<HealthIssue>> problemGroups = _groupIssues(problems);
    final List<List<HealthIssue>> advisoryGroups = _groupIssues(advisories);
    final bool canCheck = (controller?.available ?? false) && !_busy;

    return Scaffold(
      appBar: AppBar(title: const Text(ProtectionHealthScreen.title)),
      body: SafeArea(
        child: ListView(
          key: const Key('health_details_list'),
          padding: DsInsets.screen,
          children: <Widget>[
            Semantics(
              container: true,
              label: 'Protection status: ${status.title}',
              child: SecurityStatusBanner(
                key: const Key('health_details_status'),
                level: status.level,
                title: status.title,
                message: status.message,
                footer: report == null
                    ? null
                    : Text(
                        'Last checked at '
                        '${_time(context, report.observedAt)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: palette.textSecondary,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: DsSpacing.md),
            Align(
              alignment: Alignment.centerLeft,
              child: DsButton(
                key: const Key('health_check_again'),
                label: checking ? 'Checking…' : 'Check again',
                icon: Icons.refresh,
                variant: DsButtonVariant.outline,
                onPressed: canCheck && !checking ? _checkAgain : null,
              ),
            ),
            if (_notice != null) ...<Widget>[
              const SizedBox(height: DsSpacing.md),
              Semantics(
                liveRegion: true,
                child: DsCard(
                  key: const Key('health_repair_notice'),
                  child: Text(_notice!),
                ),
              ),
            ],
            if (problems.isNotEmpty) ...<Widget>[
              const SizedBox(height: DsSpacing.xl),
              DsSectionTitle(
                problems.length == 1 ? 'Issue' : 'Issues (${problems.length})',
              ),
              const SizedBox(height: DsSpacing.md),
              for (final List<HealthIssue> group in problemGroups)
                _IssueGroupCard(
                  issues: group,
                  busy: _busy || checking,
                  onRepair: _repair,
                ),
            ],
            if (advisories.isNotEmpty) ...<Widget>[
              const SizedBox(height: DsSpacing.lg),
              const DsSectionTitle('Advisories'),
              const SizedBox(height: DsSpacing.md),
              for (final List<HealthIssue> group in advisoryGroups)
                _IssueGroupCard(
                  issues: group,
                  busy: _busy || checking,
                  onRepair: _repair,
                ),
            ],
            const SizedBox(height: DsSpacing.xl),
            DsCard(
              key: const Key('health_scope_note'),
              child: Text(
                HealthPresentation.secureScope,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _time(BuildContext context, DateTime at) =>
      MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay.fromDateTime(at.toLocal()),
      );
}

/// Groups overlapping engine checks that share one repair destination.
/// The underlying issues remain intact and are individually available in the
/// expanded details; only the repeated action is consolidated.
List<List<HealthIssue>> _groupIssues(List<HealthIssue> issues) {
  final List<List<HealthIssue>> groups = <List<HealthIssue>>[];
  final Map<String, List<HealthIssue>> byRepair = <String, List<HealthIssue>>{};
  for (final HealthIssue issue in issues) {
    final HealthRepairPlan plan = HealthPresentation.repair(issue);
    final String? key = switch (plan.kind) {
      HealthRepairKind.openSetupScreen => 'setup:${plan.route}',
      HealthRepairKind.openSystemSettings => 'settings:${plan.settingsTarget}',
      HealthRepairKind.restartProtection => 'restart',
      HealthRepairKind.openTab => 'tab:${plan.tab}',
      HealthRepairKind.checkAgain => 'check_again',
      HealthRepairKind.guidanceOnly => null,
    };
    if (key == null) {
      groups.add(<HealthIssue>[issue]);
      continue;
    }
    final List<HealthIssue>? group = byRepair[key];
    if (group == null) {
      final List<HealthIssue> created = <HealthIssue>[issue];
      byRepair[key] = created;
      groups.add(created);
    } else {
      group.add(issue);
    }
  }
  return groups;
}

class _IssueGroupCard extends StatefulWidget {
  const _IssueGroupCard({
    required this.issues,
    required this.busy,
    required this.onRepair,
  });

  final List<HealthIssue> issues;
  final bool busy;
  final Future<void> Function(HealthIssue, HealthRepairPlan) onRepair;

  @override
  State<_IssueGroupCard> createState() => _IssueGroupCardState();
}

class _IssueGroupCardState extends State<_IssueGroupCard> {
  bool _expanded = false;

  String _featureName(HealthComponent component) => switch (component) {
        HealthComponent.protectionConfiguration => 'Protection setup',
        HealthComponent.nativeEnforcement => 'Protection switch',
        HealthComponent.overlay => 'Display over apps',
        HealthComponent.accessibilityDetection => 'Accessibility',
        HealthComponent.usageAccessDetection => 'Usage Access',
        HealthComponent.watcher => 'Protection service',
        HealthComponent.shield => 'Lock screen cover',
        HealthComponent.notifications => 'Notifications',
        HealthComponent.backgroundRestriction => 'Background activity',
        HealthComponent.oemBackgroundControls => 'Phone battery controls',
        HealthComponent.batterySaver => 'Battery Saver',
        HealthComponent.biometric => 'Fingerprint unlock',
        HealthComponent.nativeHealth => 'Protection engine',
      };

  IconData _featureIcon(HealthComponent component) => switch (component) {
        HealthComponent.protectionConfiguration => Icons.tune_rounded,
        HealthComponent.nativeEnforcement => Icons.power_settings_new_rounded,
        HealthComponent.overlay => Icons.layers_rounded,
        HealthComponent.accessibilityDetection => Icons.accessibility_new_rounded,
        HealthComponent.usageAccessDetection => Icons.bar_chart_rounded,
        HealthComponent.watcher => Icons.sync_rounded,
        HealthComponent.shield => Icons.shield_rounded,
        HealthComponent.notifications => Icons.notifications_active_rounded,
        HealthComponent.backgroundRestriction => Icons.battery_alert_rounded,
        HealthComponent.oemBackgroundControls => Icons.settings_suggest_rounded,
        HealthComponent.batterySaver => Icons.battery_alert_rounded,
        HealthComponent.biometric => Icons.fingerprint_rounded,
        HealthComponent.nativeHealth => Icons.health_and_safety_rounded,
      };

  String _statusLabel(HealthIssueCategory category) => switch (category) {
        HealthIssueCategory.setup => 'Setup needed',
        HealthIssueCategory.userChoice => 'Your choice',
        HealthIssueCategory.revoked => 'Permission off',
        HealthIssueCategory.interrupted => 'Stopped',
        HealthIssueCategory.restricted => 'Restricted',
        HealthIssueCategory.uncertain => 'Unconfirmed',
        HealthIssueCategory.advisory => 'Advisory',
      };

  String _actionLabel(HealthRepairPlan plan) {
    if (plan.kind == HealthRepairKind.openSetupScreen) {
      return switch (plan.route) {
        RouteNames.overlaySetup => 'Allow',
        RouteNames.accessibilitySetup => 'Set up',
        RouteNames.usageAccess => 'Set up',
        _ => 'Continue',
      };
    }
    return switch (plan.kind) {
      HealthRepairKind.openTab => plan.tab == HealthPresentation.appsTab
          ? 'Choose apps'
          : 'Set up',
      HealthRepairKind.openSystemSettings => 'Settings',
      HealthRepairKind.restartProtection => 'Restart',
      HealthRepairKind.checkAgain => 'Check',
      HealthRepairKind.guidanceOnly => '',
      HealthRepairKind.openSetupScreen => 'Set up',
    };
  }

  @override
  Widget build(BuildContext context) {
    final HealthIssue primary = widget.issues.first;
    final HealthIssueView view = HealthPresentation.issue(primary);
    final HealthRepairPlan plan = view.repair;
    final ThemeData theme = Theme.of(context);
    final DsPalette palette = context.dsColors;
    final Color tone = view.tone.colorOf(palette);
    final bool hasAction = plan.hasAction;

    return Padding(
      padding: const EdgeInsets.only(bottom: DsSpacing.sm),
      child: DsCard(
        key: ValueKey<String>(
          'health_issue_${primary.code.id}_${primary.component.id}',
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: tone.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(_featureIcon(primary.component),
                      size: 18, color: tone),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _featureName(primary.component),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          DsStatusPill(
                            label: _statusLabel(primary.category),
                            tone: view.tone,
                          ),
                          if (widget.issues.length > 1)
                            Text(
                              '${widget.issues.length} checks',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: palette.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (hasAction) ...<Widget>[
                  const SizedBox(width: 4),
                  DsButton(
                    key: ValueKey<String>('health_repair_${primary.code.id}'),
                    label: _actionLabel(plan),
                    size: DsButtonSize.medium,
                    variant: primary.severity == HealthIssueSeverity.advisory
                        ? DsButtonVariant.outline
                        : DsButtonVariant.primary,
                    onPressed: widget.busy
                        ? null
                        : () => widget.onRepair(primary, plan),
                  ),
                ],
                const SizedBox(width: 2),
                SizedBox(
                  width: 48,
                  height: 48,
                  child: IconButton(
                    key: ValueKey<String>(
                        'health_issue_expand_${primary.code.id}'),
                    tooltip: _expanded ? 'Hide details' : 'Show details',
                    padding: EdgeInsets.zero,
                    onPressed: () => setState(() => _expanded = !_expanded),
                    icon: Icon(
                      _expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      color: palette.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            if (_expanded) ...<Widget>[
              const Divider(height: 16),
              for (int index = 0; index < widget.issues.length; index++) ...<Widget>[
                if (index > 0) const SizedBox(height: 10),
                _IssueExplanation(
                  issue: widget.issues[index],
                  showIssueKey: index > 0,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _IssueExplanation extends StatelessWidget {
  const _IssueExplanation({
    required this.issue,
    required this.showIssueKey,
  });

  final HealthIssue issue;
  final bool showIssueKey;

  @override
  Widget build(BuildContext context) {
    final HealthIssueView view = HealthPresentation.issue(issue);
    final ThemeData theme = Theme.of(context);
    final DsPalette palette = context.dsColors;
    return Column(
      key: showIssueKey
          ? ValueKey<String>(
              'health_issue_${issue.code.id}_${issue.component.id}',
            )
          : null,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          view.title,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          view.explanation,
          style: theme.textTheme.bodySmall?.copyWith(
            color: palette.textSecondary,
            height: 1.35,
          ),
        ),
        if (view.repair.guidance != null) ...<Widget>[
          const SizedBox(height: 5),
          Text(
            view.repair.guidance!,
            key: ValueKey<String>('health_guidance_${issue.code.id}'),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}
