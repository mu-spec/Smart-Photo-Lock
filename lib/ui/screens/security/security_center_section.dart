import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_container.dart';
import '../../../app/app_scope.dart';
import '../../../app/router.dart';
import '../../../data/models/app_security_level.dart';
import '../../../data/models/protected_app.dart';
import '../../../data/models/security_recommendation.dart';
import '../../../design_system/design_system.dart';
import '../../../protection/health/protection_health_engine.dart';
import '../../../protection/health/protection_health_monitor.dart';
import '../../../services/capability_monitor.dart';
import '../../../utilities/result.dart';
import '../health/health_presentation.dart';
import '../health/health_resume_trigger.dart';
import '../health/protection_health_controller.dart';
import 'security_center_recommendations.dart';
import 'security_center_summary.dart';
import 'security_recommendations_card.dart';
import 'security_score.dart';
import 'security_score_card.dart';

/// Phase 9 / M1 — Security Center (PRD 9A–9D), shown in Security Activity.
/// A compact status-and-count card on the Security landing reuses its live
/// health and protected-app data without duplicating the detailed dashboard.
///
/// Read-only overview:
///  * **Protection Health (9D):** the ONE shared Phase 7 monitor through a
///    [ProtectionHealthController] (staleness re-applied on every read, a
///    failed refresh shows "Status unavailable", an after-change refresh
///    hides an old SECURE while checking). Wording comes from
///    [HealthPresentation]; Health Details and Fix protection reuse the
///    existing `/protection/health` route.
///  * **Protected apps (9B):** counts per saved level from
///    `ProtectedAppsRepository.getProtectedApps()` ([ProtectedAppsSummary]).
///    A read failure shows "unavailable", never zero.
///  * **Critical apps (9C):** the saved Critical assignment, kept separate
///    from whether protection is working now ([CriticalProtectionStatus]).
///  * **Security score (Phase 9 / M2, PRD 9E/9F):** [SecurityScore.assess]
///    over the SAME inputs: the health report above, the saved apps from
///    the same read (with native-confirmed levels captured at that moment)
///    and the re-lock grace (`LockSettingsRepository.getGracePeriod`, read
///    together with the apps). It is recomputed on every build, so it can
///    never disagree with the cards. A failed read clears its inputs.
///  * **Recommended improvements (Phase 9 / M3):**
///    [SecurityCenterRecommendations.assess] over the SAME score inputs plus
///    the dismissed-suggestion set (read in the same guarded load). Its
///    buttons open existing screens (Health Details, Apps) or ask the
///    Security tab to show an existing control ([onShowSetting]); "Don't
///    suggest again" writes only the existing dismissal preference.
///
/// Refresh is event driven only (no polling): when the Security tab first
/// becomes visible, when it becomes visible again, when the app returns to
/// the foreground while it is visible, when the Security tab's route becomes
/// the top route again (return from Health Details or a setup screen), and
/// on "Check again" / "Try again". Concurrent health requests share one
/// probe in the monitor.
///
/// Security boundary: it never writes a level or protection record,
/// authorizes, creates grace, touches a challenge or ticket, resets
/// lockout, or starts the watcher. Changes happen only in the existing
/// Apps tab and health repair flows.
class SecurityCenterSection extends StatefulWidget {
  const SecurityCenterSection({
    super.key,
    this.isActive = true,
    this.onNavigate,
    this.healthMonitor,
    this.settingsRevision = 0,
    this.onShowSetting,
    this.compactOverview = false,
    this.onOpenActivity,
  });

  /// Whether the Security tab is the visible tab.
  final bool isActive;

  /// Main-shell tab switch (Apps tab for "Manage apps").
  final ValueChanged<int>? onNavigate;

  /// Health source override (tests only, e.g. a monitor with a test
  /// clock). Production uses the shared `AppContainer.protectionHealth`.
  @visibleForTesting
  final ProtectionHealthMonitor? healthMonitor;

  /// Bumped by the Security tab after its re-lock grace setting changes,
  /// so the score's settings input is read again (event driven, no
  /// polling).
  final int settingsRevision;

  /// Phase 9 / M3: asks the Security tab to scroll to one of its existing
  /// controls (nothing is changed).
  final ValueChanged<SecurityCenterTarget>? onShowSetting;

  /// Renders only the live protection status and protected-app count for the
  /// Security landing. The full dashboard remains on Security Activity.
  final bool compactOverview;

  /// Destination for the compact overview card.
  final VoidCallback? onOpenActivity;

  static const String title = 'Security Center';
  static const String intro =
      'What Smart App Lock protects, and whether protection is working on '
      'the last check.';
  static const String healthHeading = 'PROTECTION HEALTH';
  static const String viewDetailsLabel = 'View details';
  static const String fixProtectionLabel = 'Fix protection';
  static const String checkAgainLabel = 'Check again';
  static const String checkingLabel = 'Checking…';

  static const String appsHeading = 'Protected apps';
  static String totalLabel(int n) =>
      n == 1 ? '1 app protected' : '$n apps protected';
  static const String loadingAppsLabel = 'Loading protected apps…';
  static const String appsUnavailableTitle = 'Protected apps unavailable';
  static const String appsUnavailableMessage =
      'The saved list could not be read, so no counts are shown. This does '
      'not mean that no apps are protected.';
  static const String retryLabel = 'Try again';
  static const String emptyTitle = 'No apps are protected yet';
  static const String emptyMessage =
      'Choose the apps you want Smart App Lock to lock.';
  static const String chooseAppsLabel = 'Choose apps';
  static const String manageAppsLabel = 'Manage apps';
  static String heldStricterLabel(int n) => n == 1
      ? '1 app still re-locks at a stricter level until its lower level is '
          'confirmed.'
      : '$n apps still re-lock at a stricter level until their lower levels '
          'are confirmed.';

  static const String criticalHeading = 'Critical apps';
  static String criticalAssignedLabel(int n) =>
      n == 1 ? '1 app assigned Critical' : '$n apps assigned Critical';
  static const String criticalNoneMessage =
      'No apps are assigned Critical. Critical asks for your PIN or pattern '
      'every time you return to the app.';
  static const String assignedRowLabel = 'Assigned level';
  static const String enforcementRowLabel = 'Working now';
  static const String assignmentNote =
      'The assigned level is a saved setting. It only takes effect while '
      'protection is working.';

  /// Short status shown next to "Working now".
  static String criticalStatusLabel(CriticalProtectionStatus s) => switch (s) {
        CriticalProtectionStatus.none => '',
        CriticalProtectionStatus.checksPassed => 'Checks passed',
        CriticalProtectionStatus.attention => 'Needs attention',
        CriticalProtectionStatus.offline => 'Not working',
        CriticalProtectionStatus.unconfirmed => 'Not confirmed',
      };

  static String criticalStatusMessage(CriticalProtectionStatus s) =>
      switch (s) {
        CriticalProtectionStatus.none => '',
        CriticalProtectionStatus.checksPassed =>
          'Protection checks passed on the last check. Critical apps ask for '
              'your PIN or pattern on every return that Android reports.',
        CriticalProtectionStatus.attention =>
          'Protection needs attention, so Critical locking may be limited '
              'until it is resolved.',
        CriticalProtectionStatus.offline => HealthPresentation.offlineMessage,
        CriticalProtectionStatus.unconfirmed =>
          'Protection has not been confirmed, so Critical locking cannot be '
              'confirmed either.',
      };

  @override
  State<SecurityCenterSection> createState() => _SecurityCenterSectionState();
}

enum _AppsLoad { loading, loaded, failed }

class _SecurityCenterSectionState extends State<SecurityCenterSection>
    with AutomaticKeepAliveClientMixin {
  ProtectionHealthController? _health;
  late final HealthResumeTrigger _resume =
      HealthResumeTrigger(onResumed: _onAppResumed);

  _AppsLoad _appsLoad = _AppsLoad.loading;
  ProtectedAppsSummary? _summary;

  /// Phase 9 / M2 score inputs from the same read as [_summary]: the
  /// records, the native-confirmed levels at that moment, and the grace.
  List<ProtectedApp> _apps = const <ProtectedApp>[];
  Map<String, AppSecurityLevel> _nativeLevels =
      const <String, AppSecurityLevel>{};
  _AppsLoad _graceLoad = _AppsLoad.loading;
  Duration? _grace;

  /// Phase 9 / M3: dismissed suggestions (null = unreadable), plus the ones
  /// whose dismissal was SAVED here this session (so an older read that
  /// completes later cannot bring them back). Unsaved ones are never added.
  Set<String>? _dismissed;
  final Set<String> _sessionDismissed = <String>{};

  /// Recommendation ids whose dismissal is being saved (no double taps).
  final Set<String> _dismissing = <String>{};
  int _summaryGeneration = 0;
  bool _wasCurrent = true;
  bool _disposed = false;
  StreamSubscription<CapabilityChange>? _revocations;

  @override
  bool get wantKeepAlive => true;

  bool get _isCurrentRoute => ModalRoute.isCurrentOf(context) ?? true;

  /// Visible = the active tab AND the top route (not covered by Health
  /// Details, a setup screen or a lock challenge).
  bool get _visible => mounted && widget.isActive && _isCurrentRoute;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool current = _isCurrentRoute;
    if (_health == null) {
      _health = ProtectionHealthController(
        widget.healthMonitor ?? AppScope.read(context)?.protectionHealth,
      )..addListener(_onHealthChanged);
      _resume.attach();
      // Phase 4F parity: a permission revoked while this tab is visible is
      // re-checked at once (one event per transition, not polling).
      _revocations = AppScope.read(context)?.capabilityMonitor.changes.listen(
        (CapabilityChange change) {
          if (change.state == CapabilityState.revoked && _visible) {
            unawaited(_health?.refresh(afterChange: true));
          }
        },
      );
      _wasCurrent = current;
      if (widget.isActive && current) _refreshAll(afterChange: false);
      return;
    }
    // Back on top (Health Details, a setup or PIN screen, a challenge
    // closed): something may have changed while covered.
    if (!_wasCurrent && current && widget.isActive) {
      _refreshAll(afterChange: true);
    }
    _wasCurrent = current;
  }

  @override
  void didUpdateWidget(SecurityCenterSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive && _isCurrentRoute) {
      // Apps, PIN or permissions may have changed on another tab.
      _refreshAll(afterChange: true);
    } else if (widget.settingsRevision != oldWidget.settingsRevision &&
        _visible) {
      // The re-lock setting changed below: re-read the score inputs only.
      unawaited(_loadSummary());
    }
  }

  void _onAppResumed({required bool returned}) {
    if (!_visible) return;
    _refreshAll(afterChange: returned);
  }

  void _refreshAll({required bool afterChange}) {
    unawaited(_health?.refresh(afterChange: afterChange));
    unawaited(_loadSummary());
  }

  /// Reads the saved protected apps and (Phase 9 / M2) the re-lock grace
  /// (both read-only, concurrently). Only the newest read updates the
  /// view; a failure discards the earlier values of that input.
  Future<void> _loadSummary() async {
    final AppContainer? container = AppScope.read(context);
    final int generation = ++_summaryGeneration;
    if (container == null) {
      setState(() {
        _summary = null;
        _apps = const <ProtectedApp>[];
        _appsLoad = _AppsLoad.failed;
        _grace = null;
        _graceLoad = _AppsLoad.failed;
        _dismissed = null;
      });
      return;
    }
    if (_summary == null && _appsLoad != _AppsLoad.loading) {
      setState(() => _appsLoad = _AppsLoad.loading);
    }
    if (_grace == null && _graceLoad != _AppsLoad.loading) {
      setState(() => _graceLoad = _AppsLoad.loading);
    }
    final Future<Result<Duration>> graceRead = _readGrace(container);
    final Future<Set<String>?> dismissedRead = _readDismissed(container);
    Result<List<ProtectedApp>> result;
    try {
      result = await container.protectedApps.getProtectedApps();
    } catch (e) {
      result = Result.failure(e);
    }
    final Result<Duration> grace = await graceRead;
    final Set<String>? dismissed = await dismissedRead;
    if (_disposed || generation != _summaryGeneration) return;
    final List<ProtectedApp>? apps = result.valueOrNull;
    setState(() {
      if (result.isFailure || apps == null) {
        _summary = null;
        _apps = const <ProtectedApp>[];
        _nativeLevels = const <String, AppSecurityLevel>{};
        _appsLoad = _AppsLoad.failed;
      } else {
        _summary = ProtectedAppsSummary.fromApps(
          apps,
          nativeLevelFor: container.protectionBootstrap.nativeLevelFor,
        );
        _apps = List<ProtectedApp>.unmodifiable(apps);
        _nativeLevels = _nativeSnapshot(container, apps);
        _appsLoad = _AppsLoad.loaded;
      }
      final Duration? period = grace.valueOrNull;
      if (grace.isFailure || period == null) {
        _grace = null;
        _graceLoad = _AppsLoad.failed;
      } else {
        _grace = period;
        _graceLoad = _AppsLoad.loaded;
      }
      _dismissed = dismissed;
    });
  }

  /// The native-confirmed levels at the moment of the read (read-only).
  static Map<String, AppSecurityLevel> _nativeSnapshot(
    AppContainer container,
    List<ProtectedApp> apps,
  ) {
    final Map<String, AppSecurityLevel> levels = <String, AppSecurityLevel>{};
    for (final ProtectedApp app in apps) {
      final String pkg = app.packageName.trim();
      final AppSecurityLevel? native =
          container.protectionBootstrap.nativeLevelFor(pkg);
      if (native != null) levels[pkg] = native;
    }
    return Map<String, AppSecurityLevel>.unmodifiable(levels);
  }

  static Future<Result<Duration>> _readGrace(AppContainer container) async {
    try {
      return await container.lockSettings.getGracePeriod();
    } catch (e) {
      return Result.failure(e);
    }
  }

  /// Phase 9 / M3: the existing Phase 8 dismissal preference (advisory
  /// state only); null when it cannot be read.
  static Future<Set<String>?> _readDismissed(AppContainer container) async {
    try {
      return await container.preferences.getDismissedSecurityRecommendations();
    } catch (_) {
      return null;
    }
  }

  static ScoreSourceState _source(_AppsLoad load) => switch (load) {
        _AppsLoad.loading => ScoreSourceState.loading,
        _AppsLoad.loaded => ScoreSourceState.loaded,
        _AppsLoad.failed => ScoreSourceState.failed,
      };

  /// The Phase 9 / M2 assessment of the inputs shown right now.
  SecurityScoreAssessment _assessment(ProtectionHealthController? health) =>
      SecurityScore.assess(_scoreInputs(health));

  /// Phase 9 / M3: recommendations over exactly the score's inputs.
  RecommendationsAssessment _recommendations(
    ProtectionHealthController? health,
  ) {
    final Set<String>? dismissed = _dismissed;
    return SecurityCenterRecommendations.assess(
      RecommendationInputs(
        base: _scoreInputs(health),
        dismissed: dismissed == null
            ? null
            : <String>{...dismissed, ..._sessionDismissed},
      ),
    );
  }

  SecurityScoreInputs _scoreInputs(ProtectionHealthController? health) =>
      SecurityScoreInputs(
        appsState: _source(_appsLoad),
        apps: _apps,
        nativeLevelFor: (String pkg) => _nativeLevels[pkg],
        graceState: _source(_graceLoad),
        grace: _grace,
        health: health?.report,
        healthChecking: health?.checking ?? false,
        healthFailed: health?.failed ?? false,
      );

  void _onHealthChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _openDetails() async {
    final int? tab =
        await Navigator.of(context).pushNamed<int>(RouteNames.protectionHealth);
    if (!mounted) return;
    // The refresh after closing runs when this route is on top again
    // (didChangeDependencies), so it is not repeated here.
    if (tab != null) widget.onNavigate?.call(tab);
  }

  void _openApps() => widget.onNavigate?.call(HealthPresentation.appsTab);

  /// Phase 9 / M3: a recommendation's button. Navigation, a health refresh
  /// or scrolling only; nothing is changed here.
  void _onRecommendation(SecurityCenterRecommendation r) {
    switch (r.action) {
      case RecommendationAction.openHealthDetails:
        unawaited(_openDetails());
      case RecommendationAction.checkAgain:
        unawaited(_health?.refresh(afterChange: true));
      case RecommendationAction.openApps:
        _openApps();
      case RecommendationAction.showAuthentication:
        widget.onShowSetting?.call(SecurityCenterTarget.authentication);
      case RecommendationAction.showRelock:
        widget.onShowSetting?.call(SecurityCenterTarget.relock);
    }
  }

  /// Phase 9 / M3: "Don't suggest again" (optional items only), through the
  /// existing advisory preference shared with the Apps tab.
  ///
  /// Not optimistic: a suggestion is hidden only after its key is saved, so
  /// what is hidden stays hidden after a restart. If a save fails, the
  /// suggestion stays visible (keys saved before the failure stay hidden)
  /// and a message says so, with Try again. Dismissals are not a score
  /// input and never touch a level, a setting or native enforcement.
  Future<void> _dismissRecommendation(SecurityCenterRecommendation r) async {
    if (_disposed || !r.dismissible || !_dismissing.add(r.id)) return;
    final AppContainer? container = AppScope.read(context);
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    final List<String> saved = <String>[];
    bool failed = container == null;
    if (container != null) {
      for (final String key in r.dismissalKeys) {
        try {
          await container.preferences.dismissSecurityRecommendation(key);
          saved.add(key);
        } catch (_) {
          failed = true;
          break;
        }
      }
    }
    _dismissing.remove(r.id);
    if (_disposed) return;
    if (saved.isNotEmpty) setState(() => _sessionDismissed.addAll(saved));
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        failed
            ? SnackBar(
                content: const Text(
                  SecurityRecommendations.dismissNotSavedMessage,
                ),
                action: SnackBarAction(
                  label: SecurityRecommendations.dismissRetryLabel,
                  onPressed: () => unawaited(_dismissRecommendation(r)),
                ),
              )
            : const SnackBar(
                content: Text(SecurityRecommendationsCard.dismissedMessage),
              ),
      );
  }

  @override
  void dispose() {
    _disposed = true;
    _summaryGeneration++;
    _resume.detach();
    unawaited(_revocations?.cancel());
    _health?.removeListener(_onHealthChanged);
    _health?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ProtectionHealthController? health = _health;
    final ProtectionHealthReport? report = health?.report;
    if (widget.compactOverview) {
      return _CompactSecurityOverviewCard(
        report: report,
        checking: health?.checking ?? false,
        failed: health?.failed ?? false,
        appsLoad: _appsLoad,
        summary: _summary,
        onTap: widget.onOpenActivity,
      );
    }
    final SecurityScoreAssessment score = _assessment(health);
    final RecommendationsAssessment recommendations =
        _recommendations(health);
    return Column(
      key: const Key('security_center'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _HealthCard(
          controller: health,
          report: report,
          onOpenDetails: _openDetails,
          onChooseApps: widget.onNavigate == null ? null : _openApps,
        ),
        const SizedBox(height: DsSpacing.sm),
        _AppsCard(
          load: _appsLoad,
          summary: _summary,
          criticalStatus: _summary == null
              ? CriticalProtectionStatus.unconfirmed
              : CriticalProtectionStatus.of(_summary!.critical, report),
          onManageApps: widget.onNavigate == null ? null : _openApps,
          onRetry: () => unawaited(_loadSummary()),
        ),
        const SizedBox(height: DsSpacing.sm),
        DsCard(
          padding: EdgeInsets.zero,
          child: ExpansionTile(
            key: const Key('security_center_score_details'),
            title: const Text(SecurityScoreCard.heading),
            subtitle: Text(_scoreSummary(score)),
            childrenPadding: const EdgeInsets.fromLTRB(
              DsSpacing.md,
              0,
              DsSpacing.md,
              DsSpacing.md,
            ),
            children: <Widget>[
              SecurityScoreCard(
                assessment: score,
                onOpenDetails:
                    (health?.available ?? false) ? _openDetails : null,
                onCheckAgain: (health?.available ?? false)
                    ? () => unawaited(health!.refresh(afterChange: true))
                    : null,
                onRetry: () => unawaited(_loadSummary()),
                onManageApps: widget.onNavigate == null ? null : _openApps,
              ),
            ],
          ),
        ),
        const SizedBox(height: DsSpacing.sm),
        DsCard(
          padding: EdgeInsets.zero,
          child: ExpansionTile(
            key: const Key('security_center_recommendation_details'),
            title: const Text('Recommended improvements'),
            subtitle: Text(_recommendationSummary(recommendations)),
            childrenPadding: const EdgeInsets.fromLTRB(
              DsSpacing.md,
              0,
              DsSpacing.md,
              DsSpacing.md,
            ),
            children: <Widget>[
              SecurityRecommendationsCard(
                assessment: recommendations,
                onAction: _onRecommendation,
                onDismiss: (SecurityCenterRecommendation r) =>
                    unawaited(_dismissRecommendation(r)),
                onRetry: () => unawaited(_loadSummary()),
                onCheckAgain: (health?.available ?? false)
                    ? () => unawaited(health!.refresh(afterChange: true))
                    : null,
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _scoreSummary(SecurityScoreAssessment a) => switch (a.status) {
        SecurityScoreStatus.available => '${a.points} / 100',
        SecurityScoreStatus.provisional => 'Provisional · ${a.points} / 100',
        SecurityScoreStatus.assessing => 'Checking',
        SecurityScoreStatus.unavailable => 'Unavailable',
        SecurityScoreStatus.withheldOffline => 'Unavailable while offline',
        SecurityScoreStatus.setupNeeded => 'Finish setup to assess',
      };

  String _recommendationSummary(RecommendationsAssessment a) => switch (a.status) {
        RecommendationsStatus.assessing => 'Checking',
        RecommendationsStatus.unavailable => 'Unavailable',
        RecommendationsStatus.ready when a.items.isEmpty =>
          a.allClear ? 'No suggested changes' : 'Nothing listed',
        RecommendationsStatus.ready =>
          '${a.items.length} ${a.items.length == 1 ? 'suggestion' : 'suggestions'}',
      };

}

/// Phase 9 / M3: existing Security tab controls a recommendation can show.
enum SecurityCenterTarget { authentication, relock }

/// Phase 7 status banner, the same rules as Home's PROTECTION STATUS card.
class _CompactSecurityOverviewCard extends StatelessWidget {
  const _CompactSecurityOverviewCard({
    required this.report,
    required this.checking,
    required this.failed,
    required this.appsLoad,
    required this.summary,
    required this.onTap,
  });

  final ProtectionHealthReport? report;
  final bool checking;
  final bool failed;
  final _AppsLoad appsLoad;
  final ProtectedAppsSummary? summary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final DsPalette palette = context.dsColors;
    final ThemeData theme = Theme.of(context);
    final HealthStatusView status = HealthPresentation.status(
      report,
      checking: checking,
      failed: failed,
    );
    final String headline = switch (status.title) {
      HealthPresentation.secureTitle => 'Ready',
      HealthPresentation.attentionTitle => 'Needs attention',
      HealthPresentation.offlineTitle => 'Protection offline',
      HealthPresentation.checkingTitle => 'Checking protection…',
      HealthPresentation.unavailableTitle => 'Status unavailable',
      _ => status.title,
    };
    final String countLabel = switch (appsLoad) {
      _AppsLoad.loading => 'Checking protected apps…',
      _AppsLoad.failed => 'Protected app count unavailable',
      _AppsLoad.loaded when summary == null =>
        'Protected app count unavailable',
      _AppsLoad.loaded when summary!.total == 0 => 'No apps protected yet',
      _AppsLoad.loaded when summary!.total == 1 => '1 protected app',
      _AppsLoad.loaded => '${summary!.total} protected apps',
    };
    final bool ready = status.level == SecurityLevel.secured;
    final Color foreground = ready ? palette.onPrimary : palette.textPrimary;
    final Color iconColor = ready
        ? foreground
        : status.level.tone.colorOf(palette);
    return DsCard(
      key: const Key('security_landing_status_card'),
      padding: const EdgeInsets.all(DsSpacing.md),
      color: ready ? palette.primary : palette.surfaceElevated,
      showBorder: !ready,
      onTap: onTap,
      child: Row(
        children: <Widget>[
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: foreground.withValues(alpha: ready ? 0.14 : 0.10),
              borderRadius: BorderRadius.circular(DsRadii.lg),
            ),
            child: Icon(
              status.level == SecurityLevel.secured
                  ? Icons.verified_user_outlined
                  : status.level == SecurityLevel.vulnerable
                      ? Icons.gpp_bad_outlined
                      : status.level == SecurityLevel.atRisk
                          ? Icons.warning_amber_rounded
                          : Icons.shield_outlined,
              color: iconColor,
              size: 28,
            ),
          ),
          const SizedBox(width: DsSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Protection status',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: DsSpacing.xxs),
                Text(
                  headline,
                  key: const Key('security_landing_status_label'),
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: DsSpacing.xxs),
                Text(
                  countLabel,
                  key: const Key('security_landing_app_count'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: ready
                        ? foreground.withValues(alpha: 0.9)
                        : palette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (onTap != null) ...<Widget>[
            const SizedBox(width: DsSpacing.xs),
            Icon(Icons.chevron_right, color: foreground),
          ],
        ],
      ),
    );
  }
}

class _HealthCard extends StatelessWidget {
  const _HealthCard({
    required this.controller,
    required this.report,
    required this.onOpenDetails,
    required this.onChooseApps,
  });

  final ProtectionHealthController? controller;
  final ProtectionHealthReport? report;
  final VoidCallback onOpenDetails;
  final VoidCallback? onChooseApps;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DsPalette palette = context.dsColors;
    final ProtectionHealthController? health = controller;
    final bool checking = health?.checking ?? false;
    final HealthStatusView status = HealthPresentation.status(
      report,
      checking: health?.checking ?? false,
      failed: health?.failed ?? false,
    );
    final List<HealthIssue> problems = (report?.issues ?? const <HealthIssue>[])
        .where((HealthIssue issue) =>
            issue.severity != HealthIssueSeverity.advisory)
        .toList();
    final bool available = health?.available ?? false;
    final String detail = problems.isNotEmpty
        ? HealthPresentation.issue(problems.first).title
        : status.message;
    return KeyedSubtree(
      key: const Key('sc_health_banner'),
      child: DsCard(
        key: const Key('security_center_health'),
        padding: DsInsets.cardCompact,
        color: status.level.tone.colorOf(palette).withValues(alpha: 0.055),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              DsIconBadge(
                icon: status.level == SecurityLevel.secured
                    ? Icons.verified_user_outlined
                    : status.level == SecurityLevel.vulnerable
                        ? Icons.gpp_bad_outlined
                        : status.level == SecurityLevel.atRisk
                            ? Icons.warning_amber_rounded
                            : Icons.shield_outlined,
                tone: status.level == SecurityLevel.secured
                    ? DsIconTone.mint
                    : status.level == SecurityLevel.vulnerable ||
                            status.level == SecurityLevel.atRisk
                        ? DsIconTone.amber
                        : DsIconTone.blue,
                size: 36,
                iconSize: 19,
              ),
              const SizedBox(width: DsSpacing.sm),
              Expanded(
                child: Text(
                  status.title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: status.level.tone.colorOf(palette),
                  ),
                ),
              ),
              if (available)
                IconButton(
                  key: const Key('sc_check_again'),
                  tooltip: checking ? 'Checking' : 'Check again',
                  visualDensity: VisualDensity.compact,
                  onPressed: checking
                      ? null
                      : () => unawaited(health!.refresh(afterChange: true)),
                  icon: checking
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh, size: 19),
                ),
            ],
          ),
          Text(
            detail,
            key: const Key('sc_top_issue'),
            style: theme.textTheme.bodySmall,
          ),
          if (available &&
              status.title == 'Not Active' &&
              report?.signals.hasProtectedApps == false &&
              report?.signals.credentialConfigured == true &&
              onChooseApps != null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                key: const Key('sc_health_choose_apps'),
                onPressed: onChooseApps,
                child: const Text('Choose apps'),
              ),
            )
          else if (available && status.level != SecurityLevel.secured)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                key: const Key('sc_health_action'),
                onPressed: onOpenDetails,
                child: Text(
                  status.level == SecurityLevel.vulnerable
                      ? SecurityCenterSection.fixProtectionLabel
                      : SecurityCenterSection.viewDetailsLabel,
                ),
              ),
            ),
        ],
      ),
    ),
    );
  }

}

/// Compact actual counts from the saved protected-app records.
class _AppsCard extends StatelessWidget {
  const _AppsCard({
    required this.load,
    required this.summary,
    required this.criticalStatus,
    required this.onManageApps,
    required this.onRetry,
  });

  final _AppsLoad load;
  final ProtectedAppsSummary? summary;
  final CriticalProtectionStatus criticalStatus;
  final VoidCallback? onManageApps;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DsPalette palette = context.dsColors;
    final ProtectedAppsSummary? value = summary;
    final bool failed = load == _AppsLoad.failed ||
        (load == _AppsLoad.loaded && value == null);
    final bool loading = value == null && !failed;
    final Color criticalColor = switch (criticalStatus) {
      CriticalProtectionStatus.checksPassed => palette.success,
      CriticalProtectionStatus.attention => palette.warning,
      CriticalProtectionStatus.offline => palette.danger,
      CriticalProtectionStatus.unconfirmed => palette.textSecondary,
      CriticalProtectionStatus.none => palette.textSecondary,
    };
    final String? criticalState = value == null || value.critical == 0
        ? null
        : switch (criticalStatus) {
            CriticalProtectionStatus.checksPassed => 'Checks passed',
            CriticalProtectionStatus.attention => 'Needs attention',
            CriticalProtectionStatus.offline => 'Not working',
            CriticalProtectionStatus.unconfirmed => 'Not confirmed',
            CriticalProtectionStatus.none => null,
          };
    return DsCard(
      key: const Key('security_center_apps'),
      padding: DsInsets.cardCompact,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  SecurityCenterSection.appsHeading,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (failed)
                IconButton(
                  key: const Key('sc_retry_apps'),
                  tooltip: SecurityCenterSection.retryLabel,
                  visualDensity: VisualDensity.compact,
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh, size: 19),
                )
              else if (onManageApps != null)
                IconButton(
                  key: const Key('sc_manage_apps'),
                  tooltip: SecurityCenterSection.manageAppsLabel,
                  visualDensity: VisualDensity.compact,
                  onPressed: onManageApps,
                  icon: const Icon(Icons.chevron_right),
                ),
            ],
          ),
          if (failed)
            Text(
              SecurityCenterSection.appsUnavailableTitle,
              key: const Key('sc_apps_unavailable'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.warning,
              ),
            )
          else if (loading)
            Text(
              SecurityCenterSection.loadingAppsLabel,
              key: const Key('sc_apps_loading'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.textSecondary,
              ),
            )
          else ...<Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: _Metric(
                    key: const Key('sc_total'),
                    label: SecurityCenterSection.totalLabel(value!.total),
                    value: '${value.total}',
                  ),
                ),
                const SizedBox(width: DsSpacing.sm),
                Expanded(
                  child: KeyedSubtree(
                    key: const Key('security_center_critical'),
                    child: KeyedSubtree(
                      key: const Key('sc_critical_count'),
                      child: _Metric(
                        key: const Key('sc_count_critical'),
                        label: 'Critical apps',
                        value: '${value.critical}',
                        valueColor: criticalColor,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: DsSpacing.xs),
            Row(
              children: <Widget>[
                Expanded(
                  child: _Metric(
                    key: const Key('sc_count_standard'),
                    label: 'Standard',
                    value: '${value.standard}',
                  ),
                ),
                const SizedBox(width: DsSpacing.sm),
                Expanded(
                  child: _Metric(
                    key: const Key('sc_count_sensitive'),
                    label: 'Sensitive',
                    value: '${value.sensitive}',
                  ),
                ),
              ],
            ),
            if (value.critical > 0) ...<Widget>[
              const SizedBox(height: DsSpacing.xs),
              Text(
                SecurityCenterSection.criticalAssignedLabel(value.critical),
                key: const Key('sc_critical_assigned'),
                style: theme.textTheme.bodySmall,
              ),
              Text(
                value.criticalLabels.join(', '),
                key: const Key('sc_critical_names'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.textSecondary,
                ),
              ),
            ],
            if (criticalState != null) ...<Widget>[
              const SizedBox(height: DsSpacing.xs),
              Text(
                criticalState,
                key: const Key('sc_critical_status'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: criticalColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (value.heldStricter > 0) ...<Widget>[
              const SizedBox(height: DsSpacing.xs),
              Text(
                SecurityCenterSection.heldStricterLabel(value.heldStricter),
                key: const Key('sc_held_stricter'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.warning,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(value, style: theme.textTheme.titleLarge?.copyWith(color: valueColor)),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: context.dsColors.textSecondary,
          ),
        ),
      ],
    );
  }
}
