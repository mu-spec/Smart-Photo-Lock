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
          padding: const EdgeInsets.only(bottom: 20),
          children: <Widget>[
            const _BrandHeader(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _ProtectionStatusCard(
                    controller: _health,
                    onOpenDetails: _openDetails,
                  ),
                  const SizedBox(height: 12),
                  _SummaryCard(
                    apps: _protectedApps,
                    profiles: _profiles,
                    appsReadFailed: _appsReadFailed,
                    profilesReadFailed: _profilesReadFailed,
                    loading: _summaryLoading,
                  ),
                  const SizedBox(height: 20),
                  Text('Quick access',
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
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
    final double headerHeight = 166 + ((scale - 1).clamp(0.0, 1.2) * 32);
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
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
              child: Row(
                children: <Widget>[
                  const BrandShieldIllustration(
                    size: 104,
                    semanticLabel: 'Smart App Lock shield and lock',
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Smart App Lock',
                          style: text.headlineSmall?.copyWith(
                            color: palette.onPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          'Lock apps. Keep privacy.',
                          style: text.bodyMedium?.copyWith(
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
    required this.onOpenDetails,
  });

  final ProtectionHealthController? controller;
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
    final String? actionLabel = !available
        ? null
        : report?.state == ProtectionHealthState.protectionOffline
            ? 'Fix protection'
            : 'View details';
    final Color tone = status.level.tone.colorOf(palette);
    final Widget illustration = Container(
      width: 108,
      height: 108,
      decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          BrandShieldIllustration(size: 86, semanticLabel: null),
          Positioned(
            right: 4,
            bottom: 5,
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: tone,
                shape: BoxShape.circle,
                border: Border.all(color: palette.surface, width: 3),
              ),
              child: Icon(status.level.icon, color: palette.onPrimary, size: 18),
            ),
          ),
        ],
      ),
    );
    final Widget refresh = available
        ? IconButton(
            key: const Key('home_check_again'),
            tooltip: 'Check again',
            onPressed: checking
                ? null
                : () => unawaited(health!.refresh(afterChange: true)),
            icon: checking
                ? SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: palette.primary,
                    ),
                  )
                : Icon(Icons.refresh_rounded, color: palette.primary, size: 23),
          )
        : const SizedBox.shrink();
    final Widget heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'PROTECTION STATUS',
          style: theme.textTheme.labelMedium?.copyWith(
            color: palette.textSecondary,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.7,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          status.title,
          style: theme.textTheme.titleLarge?.copyWith(
            color: tone,
            fontWeight: FontWeight.w800,
            height: 1.12,
          ),
        ),
      ],
    );

    return Semantics(
      container: true,
      label: 'Protection status: ${status.title}',
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: palette.textPrimary.withValues(alpha: 0.07),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: DsCard(
        key: const Key('home_protection_status'),
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final bool compact = constraints.maxWidth < 300 ||
                    MediaQuery.textScalerOf(context).scale(14) > 18;
                if (compact) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      SizedBox(
                        height: 108,
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            illustration,
                            if (available)
                              Positioned(right: 0, top: 0, child: refresh),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      heading,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    illustration,
                    const SizedBox(width: 16),
                    Expanded(child: heading),
                    refresh,
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            Text(
              status.message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: palette.textSecondary,
                height: 1.4,
              ),
            ),
            if (problems.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: tone.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: tone.withValues(alpha: 0.2)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(Icons.info_outline_rounded, color: tone, size: 20),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        problems.length == 1
                            ? HealthPresentation.issue(problems.first).title
                            : '${HealthPresentation.issue(problems.first).title} '
                                '(+${problems.length - 1} more)',
                        key: const Key('home_top_issue'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: palette.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (actionLabel != null) ...<Widget>[
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: DsButton(
                  label: actionLabel,
                  size: DsButtonSize.large,
                  variant: DsButtonVariant.primary,
                  onPressed: onOpenDetails,
                ),
              ),
            ],
          ],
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
  });

  final List<ProtectedApp>? apps;
  final SecurityProfileSet? profiles;
  final bool appsReadFailed;
  final bool profilesReadFailed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final DsPalette palette = context.dsColors;
    final List<ProtectedApp>? savedApps = apps;
    final Map<AppSecurityLevel, int> counts = <AppSecurityLevel, int>{
      for (final AppSecurityLevel level in AppSecurityLevel.values) level: 0,
    };
    if (savedApps != null) {
      for (final ProtectedApp app in savedApps) {
        counts.update(app.securityLevel, (int count) => count + 1);
      }
    }
    final String appCount = loading
        ? '…'
        : appsReadFailed
            ? 'Unavailable'
            : '${savedApps?.length ?? 0}';
    final String profileName = loading
        ? '…'
        : profilesReadFailed
            ? 'Unavailable'
            : profiles?.active.name ?? 'Unavailable';
    final String levels = loading
        ? '…'
        : appsReadFailed
            ? 'Unavailable'
            : '${counts[AppSecurityLevel.standard] ?? 0} · '
                '${counts[AppSecurityLevel.sensitive] ?? 0} · '
                '${counts[AppSecurityLevel.critical] ?? 0}';

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: palette.textPrimary.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: DsCard(
      key: const Key('home_summary'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: _SummaryMetric(
              label: 'Protected apps',
              value: appCount,
              suffix: 'apps',
              tone: palette.primary,
            ),
          ),
          Container(width: 1, height: 46, color: palette.border),
          Expanded(
            child: _SummaryMetric(
              label: 'Profile',
              value: profileName,
              tone: palette.info,
            ),
          ),
          Container(width: 1, height: 46, color: palette.border),
          Expanded(
            child: _SummaryMetric(
              label: 'Std · Sens · Crit',
              value: levels,
              tone: palette.lavenderForeground,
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
    required this.label,
    required this.value,
    required this.tone,
    this.suffix,
  });

  final String label;
  final String value;
  final String? suffix;
  final Color tone;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final DsPalette palette = context.dsColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: text.bodySmall?.copyWith(color: palette.textSecondary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 5),
          Text(
            suffix == null ? value : '$value $suffix',
            style: text.titleSmall?.copyWith(
              color: tone,
              fontWeight: FontWeight.w800,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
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
    return Column(
      children: <Widget>[
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: _QuickTile(
                  key: const Key('quick_access_apps'),
                  icon: Icons.grid_view_rounded,
                  label: 'Apps',
                  subtitle: 'Choose what to protect',
                  tone: DsIconTone.mint,
                  onTap: onApps,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _QuickTile(
                  key: const Key('quick_access_smart_rules'),
                  icon: Icons.bolt_outlined,
                  label: 'Smart Rules',
                  subtitle: 'Automate your locks',
                  tone: DsIconTone.amber,
                  onTap: onRules,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: _QuickTile(
                  key: const Key('quick_access_profiles'),
                  icon: Icons.layers_outlined,
                  label: 'Security Profiles',
                  subtitle: 'Manage your profiles',
                  tone: DsIconTone.lavender,
                  onTap: onProfiles,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _QuickTile(
                  key: const Key('quick_access_security_center'),
                  icon: Icons.shield_outlined,
                  label: 'Security Center',
                  subtitle: 'Review protection health',
                  tone: DsIconTone.blue,
                  onTap: onSecurityCenter,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({
    super.key,
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.tone,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final DsIconTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: context.dsColors.textPrimary.withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: DsCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 15),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          DsIconBadge(icon: icon, tone: tone, size: 56, iconSize: 29),
          const SizedBox(height: 12),
          Text(
            label,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: context.dsColors.textSecondary,
              height: 1.3,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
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
