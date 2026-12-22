import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/app_scope.dart';
import '../../../app/developer_tools_gate.dart';
import '../../../app/router.dart';
import '../../../data/models/app_security_level.dart';
import '../../../data/models/protected_app.dart';
import '../../../design_system/design_system.dart';
import '../../../profiles/security_profile.dart';
import '../../../protection/health/protection_health_engine.dart';
import '../../../utilities/result.dart';
import '../../widgets/brand_shield_illustration.dart';
import '../health/health_presentation.dart';
import '../health/health_resume_trigger.dart';
import '../health/protection_health_controller.dart';
import '../smart/profiles_screen.dart';

/// Home dashboard: current protection status, saved app-level summary, active
/// profile, and direct links to the four primary tasks.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.onNavigate, this.isActive = true});

  /// Main-shell tab switch callback.
  final ValueChanged<int>? onNavigate;

  /// The shell keeps each tab alive; this reports whether Home is visible.
  final bool isActive;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  ProtectionHealthController? _health;
  late final HealthResumeTrigger _resume =
      HealthResumeTrigger(onResumed: _onAppResumed);

  List<ProtectedApp>? _protectedApps;
  SecurityProfileSet? _profiles;
  bool _appsReadFailed = false;
  bool _profilesReadFailed = false;
  bool _summaryLoading = true;
  int _summaryGeneration = 0;
  bool _initialized = false;

  bool get _visible =>
      mounted && widget.isActive && (ModalRoute.isCurrentOf(context) ?? true);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _health = ProtectionHealthController(
      AppScope.read(context)?.protectionHealth,
    )..addListener(_onHealthChanged);
    _resume.attach();
    if (widget.isActive) {
      unawaited(_health!.refresh());
      unawaited(_loadSummary());
    }
  }

  @override
  void didUpdateWidget(HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      unawaited(_health?.refresh(afterChange: true));
      unawaited(_loadSummary());
    }
  }

  void _onAppResumed({required bool returned}) {
    if (!_visible) return;
    unawaited(_health?.refresh(afterChange: returned));
    unawaited(_loadSummary());
  }

  void _onHealthChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadSummary() async {
    final int generation = ++_summaryGeneration;
    final container = AppScope.read(context);
    if (container == null) {
      _protectedApps = null;
      _profiles = null;
      _appsReadFailed = true;
      _profilesReadFailed = true;
      _summaryLoading = false;
      return;
    }

    if (_summaryLoading == false && mounted) {
      setState(() => _summaryLoading = true);
    }
    Result<List<ProtectedApp>> appsResult;
    Result<SecurityProfileSet> profilesResult;
    try {
      appsResult = await container.protectedApps.getProtectedApps();
    } catch (error) {
      appsResult = Result<List<ProtectedApp>>.failure(error);
    }
    try {
      profilesResult = await container.securityProfiles.getProfiles();
    } catch (error) {
      profilesResult = Result<SecurityProfileSet>.failure(error);
    }
    if (!mounted || generation != _summaryGeneration) return;
    setState(() {
      _protectedApps = appsResult.valueOrNull;
      _profiles = profilesResult.valueOrNull;
      _appsReadFailed = appsResult.isFailure || appsResult.valueOrNull == null;
      _profilesReadFailed =
          profilesResult.isFailure || profilesResult.valueOrNull == null;
      _summaryLoading = false;
    });
  }

  @override
  void dispose() {
    _summaryGeneration++;
    _resume.detach();
    _health?.removeListener(_onHealthChanged);
    _health?.dispose();
    super.dispose();
  }

  Future<void> _openDetails() async {
    final int? tab =
        await Navigator.of(context).pushNamed<int>(RouteNames.protectionHealth);
    if (!mounted) return;
    if (tab != null) widget.onNavigate?.call(tab);
    unawaited(_health?.refresh(afterChange: true));
    unawaited(_loadSummary());
  }

  Future<void> _openProfiles() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: ProfilesScreen.routeName),
        builder: (_) => const ProfilesScreen(),
      ),
    );
    if (mounted) unawaited(_loadSummary());
  }

  @override
  Widget build(BuildContext context) {
    final DsPalette palette = context.dsColors;
    final SystemUiOverlayStyle overlayStyle = SystemUiOverlayStyle(
      statusBarColor: palette.primary,
      statusBarIconBrightness: palette.brightness == Brightness.light
          ? Brightness.light
          : Brightness.dark,
      statusBarBrightness: palette.brightness == Brightness.light
          ? Brightness.dark
          : Brightness.light,
      systemNavigationBarColor: palette.surface,
      systemNavigationBarIconBrightness: palette.brightness == Brightness.light
          ? Brightness.dark
          : Brightness.light,
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: SafeArea(
        child: ListView(
          key: const Key('home_dashboard'),
          padding: const EdgeInsets.only(bottom: 8),
          children: <Widget>[
            const _BrandHeader(),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const SizedBox(height: 8),
                  _ProtectionStatusCard(
                    controller: _health,
                    appCount: _protectedApps?.length,
                    onApps: () => widget.onNavigate?.call(1),
                    onSetup: () => widget.onNavigate?.call(3),
                    onOpenDetails: _openDetails,
                  ),
                  const SizedBox(height: 8),
                  _SummaryCard(
                    apps: _protectedApps,
                    profiles: _profiles,
                    appsReadFailed: _appsReadFailed,
                    profilesReadFailed: _profilesReadFailed,
                    loading: _summaryLoading,
                    onApps: () => widget.onNavigate?.call(1),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Container(
                        width: 4,
                        height: 22,
                        decoration: BoxDecoration(
                          color: palette.primary,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Text('Quick access',
                          style: Theme.of(context).textTheme.titleMedium),
                    ],
                  ),
                  const SizedBox(height: 7),
                  _QuickAccessGrid(
                    onApps: () => widget.onNavigate?.call(1),
                    onRules: () => widget.onNavigate?.call(2),
                    onProfiles: _openProfiles,
                    onSecurityCenter: () => widget.onNavigate?.call(3),
                  ),
                  if (developerDiagnosticsEnabled) ...<Widget>[
                    const SizedBox(height: 16),
                    _DeveloperShortcut(
                      onTap: () => Navigator.of(context)
                          .pushNamed(RouteNames.detectionDiagnostics),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader();

  @override
  Widget build(BuildContext context) {
    final DsPalette palette = context.dsColors;
    final TextTheme text = Theme.of(context).textTheme;
    final double scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final double headerHeight = 100 + ((scale - 1).clamp(0.0, 1.2) * 24);
    return ClipPath(
      key: const Key('home_brand_header'),
      clipper: _HeaderBottomCurve(),
      child: SizedBox(
        height: headerHeight,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ColoredBox(color: palette.primary),
            CustomPaint(painter: _HeaderCurvePainter(palette)),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
              child: Row(
                children: <Widget>[
                  const BrandShieldIllustration(
                    size: 58,
                    semanticLabel: 'Smart App Lock shield and lock',
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Smart App Lock',
                          style: text.titleLarge?.copyWith(
                            color: palette.onPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Lock apps. Keep privacy.',
                          style: text.bodySmall?.copyWith(
                            color: palette.onPrimary.withValues(alpha: 0.9),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderBottomCurve extends CustomClipper<Path> {
  @override
  Path getClip(Size size) => Path()
    ..lineTo(0, size.height * 0.86)
    ..quadraticBezierTo(size.width * 0.52, size.height * 1.08,
        size.width, size.height * 0.84)
    ..lineTo(size.width, 0)
    ..close();

  @override
  bool shouldReclip(_HeaderBottomCurve oldClipper) => false;
}

class _HeaderCurvePainter extends CustomPainter {
  const _HeaderCurvePainter(this.palette);

  final DsPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final Color accent = palette.onPrimary.withValues(alpha: 0.08);
    final Paint fill = Paint()..color = accent;
    canvas.drawCircle(
      Offset(size.width * 0.98, size.height * 0.08),
      size.height * 0.72,
      fill,
    );

    final Paint line = Paint()
      ..color = palette.onPrimary.withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final Path curveOne = Path()
      ..moveTo(size.width * 0.53, size.height * 1.05)
      ..cubicTo(size.width * 0.67, size.height * 0.58, size.width * 0.85,
          size.height * 0.55, size.width * 1.05, size.height * 0.79);
    final Path curveTwo = Path()
      ..moveTo(size.width * 0.65, size.height * 1.05)
      ..cubicTo(size.width * 0.78, size.height * 0.72, size.width * 0.91,
          size.height * 0.71, size.width * 1.05, size.height * 0.91);
    canvas.drawPath(curveOne, line);
    canvas.drawPath(curveTwo, line);
  }

  @override
  bool shouldRepaint(_HeaderCurvePainter oldDelegate) =>
      oldDelegate.palette.primary != palette.primary ||
      oldDelegate.palette.onPrimary != palette.onPrimary;
}

class _ProtectionStatusCard extends StatelessWidget {
  const _ProtectionStatusCard({
    required this.controller,
    required this.appCount,
    required this.onApps,
    required this.onSetup,
    required this.onOpenDetails,
  });

  final ProtectionHealthController? controller;
  final int? appCount;
  final VoidCallback onApps;
  final VoidCallback onSetup;
  final VoidCallback onOpenDetails;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DsPalette palette = context.dsColors;
    final ProtectionHealthController? health = controller;
    final ProtectionHealthReport? report = health?.report;
    final bool checking = health?.checking ?? false;
    final HealthStatusView status = HealthPresentation.status(
      report,
      checking: checking,
      failed: health?.failed ?? false,
    );
    final List<HealthIssue> problems = (report?.issues ?? const <HealthIssue>[])
        .where((HealthIssue issue) =>
            issue.severity != HealthIssueSeverity.advisory)
        .toList();
    final bool available = health?.available ?? false;
    final HealthIssue? primary = problems.isEmpty ? null : problems.first;
    final bool noApps = problems.any((HealthIssue issue) =>
        issue.cause == HealthCause.noProtectedApps);
    final bool setupIncomplete = problems.any((HealthIssue issue) =>
        issue.cause == HealthCause.setupIncomplete);
    final Map<HealthComponent, ComponentStatus> components =
        report?.components ?? const <HealthComponent, ComponentStatus>{};
    // No protected apps is a user-choice state, not a protection failure.
    // Only use the neutral label when the live checks required to protect an
    // app are otherwise healthy; any genuine issue keeps its warning headline.
    final bool accessibilityReady =
        components[HealthComponent.accessibilityDetection] ==
            ComponentStatus.operational;
    final bool usagePathReady =
        components[HealthComponent.usageAccessDetection] ==
                ComponentStatus.operational &&
            components[HealthComponent.watcher] ==
                ComponentStatus.operational;
    final bool detectionReady = accessibilityReady || usagePathReady;
    final bool noAppsChecksReady = noApps &&
        appCount == 0 &&
        report != null &&
        problems.length == 1 &&
        !report.stale &&
        components[HealthComponent.nativeHealth] ==
            ComponentStatus.operational &&
        components[HealthComponent.overlay] == ComponentStatus.operational &&
        components[HealthComponent.shield] == ComponentStatus.operational &&
        detectionReady;
    final String displayTitle =
        noAppsChecksReady ? 'Not Active' : status.title;

    final String? actionLabel;
    final VoidCallback? action;
    if (!available || report == null || checking) {
      actionLabel = null;
      action = null;
    } else if (noApps) {
      actionLabel = 'Choose apps';
      action = onApps;
    } else if (setupIncomplete) {
      actionLabel = 'Complete setup';
      action = onSetup;
    } else if (report.state == ProtectionHealthState.secure) {
      actionLabel = 'Manage apps';
      action = onApps;
    } else {
      actionLabel = problems.isEmpty ? 'View details' : 'Fix protection';
      action = onOpenDetails;
    }

    String message;
    if (noApps) {
      message = 'Choose apps to start protecting them.';
    } else if (setupIncomplete) {
      message = 'Finish setup to start protection.';
    } else if (primary != null) {
      message = HealthPresentation.issue(primary).title;
      if (problems.length > 1) {
        message = '$message (+${problems.length - 1} more)';
      }
    } else if (report?.state == ProtectionHealthState.secure &&
        appCount != null) {
      message = '$appCount protected ${appCount == 1 ? 'app' : 'apps'}';
    } else {
      message = status.message;
    }
    final Color tone = status.level.tone.colorOf(palette);

    final Widget illustration = Container(
      width: 62,
      height: 62,
      decoration: BoxDecoration(
        color: palette.primary,
        shape: BoxShape.circle,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          const BrandShieldIllustration(size: 52, semanticLabel: null),
          if (report?.state == ProtectionHealthState.secure)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: 23,
                height: 23,
                decoration: BoxDecoration(
                  color: palette.success,
                  shape: BoxShape.circle,
                  border: Border.all(color: palette.surface, width: 2),
                ),
                child: Icon(Icons.check_rounded,
                    size: 15, color: palette.onPrimary),
              ),
            ),
        ],
      ),
    );
    final Widget refresh = available
        ? SizedBox(
            width: 48,
            height: 48,
            child: IconButton(
              key: const Key('home_check_again'),
              tooltip: 'Check again',
              padding: EdgeInsets.zero,
              onPressed: checking
                  ? null
                  : () => unawaited(health!.refresh(afterChange: true)),
              icon: checking
                  ? SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: palette.primary,
                      ),
                    )
                  : Icon(Icons.refresh_rounded,
                      color: palette.primary, size: 21),
            ),
          )
        : const SizedBox.shrink();
    final Widget details = SizedBox(
      width: 48,
      height: 48,
      child: IconButton(
        key: const Key('home_status_details'),
        tooltip: 'Protection details',
        padding: EdgeInsets.zero,
        onPressed: onOpenDetails,
        icon: Icon(Icons.info_outline_rounded,
            color: palette.primary, size: 21),
      ),
    );
    final Widget information = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'PROTECTION STATUS',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: palette.textSecondary,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                  Text(
                    displayTitle,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: tone,
                      fontWeight: FontWeight.w800,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            details,
            refresh,
          ],
        ),
        Text(
          message,
          key: primary != null && !noApps && !setupIncomplete
              ? const Key('home_top_issue')
              : null,
          style: theme.textTheme.bodySmall?.copyWith(
            color: palette.textSecondary,
            height: 1.25,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        if (actionLabel != null && action != null) ...<Widget>[
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: DsButton(
              label: actionLabel,
              size: DsButtonSize.medium,
              variant: DsButtonVariant.primary,
              onPressed: action,
            ),
          ),
        ],
      ],
    );

    return Semantics(
      container: true,
      label: 'Protection status: $displayTitle. $message',
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: palette.textPrimary.withValues(alpha: 0.06),
              blurRadius: 12,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: DsCard(
          key: const Key('home_protection_status'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final bool compact = constraints.maxWidth < 270 ||
                  MediaQuery.textScalerOf(context).scale(14) > 19;
              if (compact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Center(child: illustration),
                    const SizedBox(height: 8),
                    information,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  illustration,
                  const SizedBox(width: 12),
                  Expanded(child: information),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.apps,
    required this.profiles,
    required this.appsReadFailed,
    required this.profilesReadFailed,
    required this.loading,
    required this.onApps,
  });

  final List<ProtectedApp>? apps;
  final SecurityProfileSet? profiles;
  final bool appsReadFailed;
  final bool profilesReadFailed;
  final bool loading;
  final VoidCallback onApps;

  @override
  Widget build(BuildContext context) {
    final DsPalette palette = context.dsColors;
    final int? appCount = apps?.length;
    final Set<AppSecurityLevel> levelsInUse = <AppSecurityLevel>{
      for (final ProtectedApp app in apps ?? const <ProtectedApp>[])
        app.securityLevel,
    };
    final String appValue = loading
        ? '…'
        : appsReadFailed
            ? 'Unavailable'
            : '$appCount ${appCount == 1 ? 'app' : 'apps'}';
    final String levelValue = loading
        ? '…'
        : appsReadFailed
            ? 'Unavailable'
            : appCount == 0
                ? 'None'
                : levelsInUse.length > 1
                    ? 'Mixed'
                    : switch (levelsInUse.first) {
                        AppSecurityLevel.standard => 'Standard',
                        AppSecurityLevel.sensitive => 'Sensitive',
                        AppSecurityLevel.critical => 'Critical',
                      };
    final Color levelColor = switch (levelValue) {
      'Standard' => palette.primary,
      'Sensitive' => palette.warning,
      'Critical' => palette.info,
      'Mixed' => palette.textPrimary,
      _ => palette.textSecondary,
    };
    final DsIconTone levelTone = switch (levelValue) {
      'Standard' => DsIconTone.mint,
      'Sensitive' => DsIconTone.amber,
      'Critical' => DsIconTone.blue,
      _ => DsIconTone.lavender,
    };
    final String profileValue = loading
        ? '…'
        : profilesReadFailed
            ? 'Unavailable'
            : profiles?.active.name ?? 'Unavailable';

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: palette.textPrimary.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: DsCard(
        key: const Key('home_summary'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        child: Row(
          children: <Widget>[
            Expanded(
              child: _SummaryMetric(
                icon: Icons.apps_rounded,
                label: 'Protected apps',
                value: appValue,
                tone: DsIconTone.mint,
                valueColor: palette.primary,
              ),
            ),
            Container(width: 1, height: 48, color: palette.border),
            Expanded(
              child: _SummaryMetric(
                icon: Icons.stacked_bar_chart_rounded,
                label: 'App level',
                value: levelValue,
                tone: levelTone,
                valueColor: levelColor,
                onTap: onApps,
              ),
            ),
            Container(width: 1, height: 48, color: palette.border),
            Expanded(
              child: _SummaryMetric(
                icon: Icons.layers_rounded,
                label: 'Active profile',
                value: profileValue,
                tone: DsIconTone.blue,
                valueColor: palette.info,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.icon,
    required this.label,
    required this.value,
    required this.tone,
    required this.valueColor,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final DsIconTone tone;
  final Color valueColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Semantics(
      button: onTap != null,
      label: '$label: $value${onTap == null ? '' : '. View per-app breakdown'}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              DsIconBadge(icon: icon, tone: tone, size: 28, iconSize: 17),
              const SizedBox(height: 3),
              Text(
                value,
                style: text.titleSmall?.copyWith(
                  color: valueColor,
                  fontWeight: FontWeight.w700,
                ),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                label,
                style: text.bodySmall?.copyWith(
                  color: context.dsColors.textSecondary,
                ),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickAccessGrid extends StatelessWidget {
  const _QuickAccessGrid({
    required this.onApps,
    required this.onRules,
    required this.onProfiles,
    required this.onSecurityCenter,
  });

  final VoidCallback onApps;
  final VoidCallback onRules;
  final VoidCallback onProfiles;
  final VoidCallback onSecurityCenter;

  @override
  Widget build(BuildContext context) {
    final double scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final double tileHeight =
        102 + ((scale - 1).clamp(0.0, 2.0) * 44).toDouble();

    Widget tile({
      required Key key,
      required IconData icon,
      required String label,
      required DsIconTone tone,
      required VoidCallback onTap,
    }) =>
        Expanded(
          child: _QuickTile(
            key: key,
            height: tileHeight,
            icon: icon,
            label: label,
            tone: tone,
            onTap: onTap,
          ),
        );

    return Column(
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            tile(
              key: const Key('quick_access_apps'),
              icon: Icons.apps_rounded,
              label: 'Apps',
              tone: DsIconTone.mint,
              onTap: onApps,
            ),
            const SizedBox(width: 8),
            tile(
              key: const Key('quick_access_smart_rules'),
              icon: Icons.bolt_rounded,
              label: 'Smart Rules',
              tone: DsIconTone.amber,
              onTap: onRules,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            tile(
              key: const Key('quick_access_profiles'),
              icon: Icons.layers_rounded,
              label: 'Security Profiles',
              tone: DsIconTone.lavender,
              onTap: onProfiles,
            ),
            const SizedBox(width: 8),
            tile(
              key: const Key('quick_access_security_center'),
              icon: Icons.verified_user_rounded,
              label: 'Security Center',
              tone: DsIconTone.blue,
              onTap: onSecurityCenter,
            ),
          ],
        ),
      ],
    );
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({
    super.key,
    required this.height,
    required this.icon,
    required this.label,
    required this.tone,
    required this.onTap,
  });

  final double height;
  final IconData icon;
  final String label;
  final DsIconTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DsPalette palette = context.dsColors;
    return Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: palette.textPrimary.withValues(alpha: 0.045),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: DsCard(
        margin: EdgeInsets.zero,
        padding: const EdgeInsets.all(8),
        onTap: onTap,
        child: SizedBox(
          height: height - 16,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Center(
                child: DsIconBadge(
                  icon: icon,
                  tone: tone,
                  size: 44,
                  iconSize: 24,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                textAlign: TextAlign.center,
                maxLines: 2,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeveloperShortcut extends StatelessWidget {
  const _DeveloperShortcut({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final DsPalette palette = context.dsColors;
    return DsCard(
      key: const Key('quick_access_diagnostics'),
      padding: const EdgeInsets.all(10),
      onTap: onTap,
      child: Row(
        children: <Widget>[
          DsIconBadge(icon: Icons.tune_rounded, tone: DsIconTone.blue),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Detection diagnostics',
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          Icon(Icons.chevron_right, color: palette.textSecondary),
        ],
      ),
    );
  }
}
