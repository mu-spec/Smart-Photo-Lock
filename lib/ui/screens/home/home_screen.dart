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
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          children: <Widget>[
            const _BrandHeader(),
            const SizedBox(height: 12),
            _ProtectionStatusCard(
              controller: _health,
              onOpenDetails: _openDetails,
            ),
            const SizedBox(height: 10),
            _SummaryCard(
              apps: _protectedApps,
              profiles: _profiles,
              appsReadFailed: _appsReadFailed,
              profilesReadFailed: _profilesReadFailed,
              loading: _summaryLoading,
            ),
            const SizedBox(height: 18),
            Row(
              children: <Widget>[
                Text('Quick access', style: Theme.of(context).textTheme.titleLarge),
              ],
            ),
            const SizedBox(height: 10),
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
    final double headerHeight =
        116 + ((scale - 1).clamp(0.0, 1.5) * 40).toDouble();
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        height: headerHeight,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ColoredBox(color: palette.primary),
            CustomPaint(painter: _HeaderCurvePainter(palette)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: <Widget>[
                  const BrandShieldIllustration(
                    size: 68,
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
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Lock apps. Keep privacy.',
                          style: text.bodySmall?.copyWith(
                            color: palette.onPrimary.withValues(alpha: 0.86),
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

    return Semantics(
      container: true,
      label: 'Protection status: ${status.title}',
      child: DsCard(
        key: const Key('home_protection_status'),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: tone.withValues(alpha: 0.11),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(status.level.icon, color: tone, size: 23),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'PROTECTION STATUS',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: palette.textSecondary,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        status.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: tone,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        status.message,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: palette.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (available)
                  IconButton(
                    key: const Key('home_check_again'),
                    tooltip: 'Check again',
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
                        : Icon(Icons.refresh, color: palette.primary, size: 20),
                  ),
              ],
            ),
            if (problems.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                problems.length == 1
                    ? HealthPresentation.issue(problems.first).title
                    : '${HealthPresentation.issue(problems.first).title} '
                        '(+${problems.length - 1} more)',
                key: const Key('home_top_issue'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (actionLabel != null) ...<Widget>[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: DsButton(
                  label: actionLabel,
                  size: DsButtonSize.small,
                  variant: DsButtonVariant.primary,
                  onPressed: onOpenDetails,
                ),
              ),
            ],
          ],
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
    final TextTheme text = Theme.of(context).textTheme;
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
    final String appSuffix = !loading && !appsReadFailed
        ? savedApps?.length == 1
            ? ' app'
            : ' apps'
        : '';

    return DsCard(
      key: const Key('home_summary'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: _SummaryMetric(
                  icon: Icons.grid_view_rounded,
                  label: 'Protected apps',
                  value: appCount,
                  valueSuffix: appSuffix,
                ),
              ),
              Container(width: 1, height: 34, color: palette.border),
              Expanded(
                child: _SummaryMetric(
                  icon: Icons.layers_outlined,
                  label: 'Profile',
                  value: profileName,
                  tone: DsIconTone.lavender,
                ),
              ),
            ],
          ),
          if (savedApps != null) ...<Widget>[
            const SizedBox(height: 9),
            Text(
              'Per-app levels',
              style: text.labelSmall?.copyWith(color: palette.textSecondary),
            ),
            const SizedBox(height: 5),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final AppSecurityLevel level in AppSecurityLevel.values)
                  _LevelCount(level: level, count: counts[level] ?? 0),
              ],
            ),
          ] else if (loading) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              'Loading app levels…',
              style: text.bodySmall?.copyWith(color: palette.textSecondary),
            ),
          ] else if (appsReadFailed) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              'App levels unavailable',
              style: text.bodySmall?.copyWith(color: palette.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.icon,
    required this.label,
    required this.value,
    this.valueSuffix = '',
    this.tone = DsIconTone.mint,
  });

  final IconData icon;
  final String label;
  final String value;
  final String valueSuffix;
  final DsIconTone tone;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final DsPalette palette = context.dsColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: <Widget>[
          DsIconBadge(icon: icon, tone: tone, size: 34, iconSize: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: text.bodySmall?.copyWith(color: palette.textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '$value$valueSuffix',
                  style: text.titleSmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LevelCount extends StatelessWidget {
  const _LevelCount({required this.level, required this.count});

  final AppSecurityLevel level;
  final int count;

  @override
  Widget build(BuildContext context) {
    final DsPalette palette = context.dsColors;
    final (Color background, Color foreground) = switch (level) {
      AppSecurityLevel.standard => (palette.mint, palette.primary),
      AppSecurityLevel.sensitive => (palette.paleBlue, palette.info),
      AppSecurityLevel.critical => (palette.lavender, palette.lavenderForeground),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(DsRadii.pill),
      ),
      child: Text(
        '${level.label} $count',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: foreground,
              fontWeight: FontWeight.w600,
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
    required this.tone,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final DsIconTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return DsCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(10),
      onTap: onTap,
      child: Row(
        children: <Widget>[
          DsIconBadge(icon: icon, tone: tone, size: 36, iconSize: 19),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.titleSmall,
            ),
          ),
        ],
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
