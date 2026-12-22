import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../design_system/design_system.dart';
import '../../../profiles/security_profile.dart';
import '../../../rules/smart_rule.dart';
import '../../../utilities/result.dart';
import 'profile_presentation.dart';
import 'profiles_screen.dart';
import 'smart_rule_presentation.dart';
import 'smart_screen.dart';

/// Compact Smart destination: entry points for scheduled rules and profiles.
class SmartHomeScreen extends StatefulWidget {
  const SmartHomeScreen({super.key, this.isActive = true, this.clock});

  final bool isActive;
  final DateTime Function()? clock;

  @override
  State<SmartHomeScreen> createState() => _SmartHomeScreenState();
}

class _SmartHomeScreenState extends State<SmartHomeScreen> {
  SecurityProfileSet? _profiles;
  List<SmartRule>? _rules;
  bool _loading = false;
  bool _failed = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started && widget.isActive) {
      _started = true;
      _load();
    }
  }

  @override
  void didUpdateWidget(SmartHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    if (_loading) return;
    final container = AppScope.read(context);
    if (container == null) {
      setState(() => _failed = true);
      return;
    }
    setState(() => _loading = true);
    final Result<List<SmartRule>> rules = await container.smartRules.getRules();
    final Result<SecurityProfileSet> profiles =
        await container.securityProfiles.getProfiles();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _rules = rules.valueOrNull;
      _profiles = profiles.valueOrNull;
      _failed = rules.isFailure || profiles.isFailure;
    });
  }

  Future<void> _openRules() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: SmartScreen.routeName),
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text(SmartRuleText.heading)),
          body: SmartScreen(clock: widget.clock, showHeading: false),
        ),
      ),
    );
    if (mounted) _load();
  }

  Future<void> _openProfiles() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: ProfilesScreen.routeName),
        builder: (_) => ProfilesScreen(clock: widget.clock),
      ),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final SecurityProfileSet? profiles = _profiles;
    final String profileDetail = profiles == null
        ? (_failed ? 'Profile status unavailable' : 'Loading profile…')
        : 'Active · ${profiles.active.name} · ${ProfileText.summary(profiles.active)}';
    final String ruleCount = _rules == null
        ? (_failed ? 'Status unavailable' : 'Loading rules…')
        : '${_rules!.length} ${_rules!.length == 1 ? 'rule' : 'rules'}';

    return SafeArea(
      child: ListView(
        key: const Key('smart_home_screen'),
        padding: const EdgeInsets.fromLTRB(
          DsSpacing.lg,
          DsSpacing.md,
          DsSpacing.lg,
          DsSpacing.xl,
        ),
        children: <Widget>[
          Semantics(
            header: true,
            child: Text('Smart', style: theme.textTheme.headlineSmall),
          ),
          const SizedBox(height: DsSpacing.md),
          _destinationCard(
            context,
            key: const Key('smart_home_rules'),
            icon: Icons.bolt_rounded,
            tone: DsIconTone.amber,
            title: SmartRuleText.heading,
            detail: _loading ? 'Loading…' : ruleCount,
            onTap: _openRules,
          ),
          const SizedBox(height: DsSpacing.sm),
          _destinationCard(
            context,
            key: const Key('smart_home_profiles'),
            icon: Icons.layers_rounded,
            tone: DsIconTone.lavender,
            title: ProfileText.manageTitle,
            detail: profileDetail,
            onTap: _openProfiles,
          ),
          if (_failed) ...<Widget>[
            const SizedBox(height: DsSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const Key('smart_home_retry'),
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _destinationCard(
    BuildContext context, {
    required Key key,
    required IconData icon,
    required DsIconTone tone,
    required String title,
    required String detail,
    required VoidCallback onTap,
  }) {
    final ThemeData theme = Theme.of(context);
    final DsPalette palette = context.dsColors;
    return DsCard(
      key: key,
      padding: const EdgeInsets.symmetric(
        horizontal: DsSpacing.md,
        vertical: DsSpacing.sm,
      ),
      onTap: onTap,
      child: Row(
        children: <Widget>[
          DsIconBadge(icon: icon, tone: tone, size: 44, iconSize: 23),
          const SizedBox(width: DsSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: theme.textTheme.titleSmall),
                const SizedBox(height: DsSpacing.xxs),
                Text(
                  detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: DsSpacing.sm),
          Icon(Icons.chevron_right, color: palette.textSecondary),
        ],
      ),
    );
  }
}
