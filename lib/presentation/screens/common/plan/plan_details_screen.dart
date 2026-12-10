import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:billberrylite/core/config/app_config.dart';
import 'package:billberrylite/core/di/service_locator.dart';
import 'package:billberrylite/core/plan/entitlements.dart';
import 'package:billberrylite/data/models/restaurant/license_model.dart';
import 'package:billberrylite/presentation/screens/common/plan/usage_limit_screen.dart';
import 'package:billberrylite/util/color.dart';
import 'package:billberrylite/util/common/app_responsive.dart';

/// Plan & Limits — what the server has assigned to this license key.
///
/// Everything shown comes from the verified, signed entitlement manifest
/// ([Entitlements]) plus the license record ([LicenseStore.licenseInfo]). When
/// an admin changes this key's plan in the License Management portal, the
/// next sync (app start, every 6 h, or "Sync now" here) replaces the manifest
/// and this screen re-renders through the [Observer].
///
/// Shared by restaurant and retail. Live usage counts live in
/// [UsageLimitScreen]; this screen is the plan-side view (all limits + features).
class PlanDetailsScreen extends StatefulWidget {
  const PlanDetailsScreen({super.key});

  @override
  State<PlanDetailsScreen> createState() => _PlanDetailsScreenState();
}

class _PlanDetailsScreenState extends State<PlanDetailsScreen> {
  DateTime? _lastSync;
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _loadLastSync();
  }

  Future<void> _loadLastSync() async {
    final v = await licenseStore.lastSyncAt();
    if (mounted) setState(() => _lastSync = v);
  }

  Future<void> _syncNow() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    final before = Entitlements.instance.planName;
    bool changed = false;
    try {
      changed = await licenseStore.refreshLicense();
    } catch (_) {}
    await _loadLastSync();
    if (!mounted) return;
    setState(() => _syncing = false);

    final messenger = ScaffoldMessenger.of(context);
    final err = licenseStore.errorMessage;
    final String msg;
    if (licenseStore.licenseInfo == null) {
      msg = licenseStore.removedNotice ?? 'License is no longer valid.';
    } else if (changed) {
      final after = Entitlements.instance.planName;
      msg = (after != null && after != before)
          ? 'Plan updated to $after'
          : 'Plan limits updated';
    } else if (err != null && err.isNotEmpty) {
      msg = err;
    } else {
      msg = 'Already up to date';
    }
    messenger.showSnackBar(SnackBar(content: Text(msg)));
  }

  /// The device's business type in the manifest's encoding (1 Restaurant, 2 Retail).
  int get _myBusinessType => AppConfig.isRetail ? 2 : 1;

  /// True if [key] applies to this store's business type (3 = Both, or unsent).
  bool _appliesHere(String key) {
    final bt = Entitlements.instance.featureBusinessType(key);
    return bt == null || bt == 3 || bt == _myBusinessType;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceLight,
      appBar: AppBar(
        backgroundColor: AppColors.white,
        surfaceTintColor: AppColors.white,
        elevation: 0.5,
        shadowColor: AppColors.cardShadow,
        iconTheme: const IconThemeData(color: AppColors.primary),
        centerTitle: false,
        title: Text(
          'Plan & Limits',
          style: GoogleFonts.poppins(
            fontSize: 19,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.primary,
          onRefresh: _syncNow,
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: AppResponsive.maxContentWidth(context),
              ),
              child: Observer(
                builder: (_) {
                  final ent = Entitlements.instance;
                  final info = licenseStore.licenseInfo;
                  final entries = ent.entries;

                  final limits = <MapEntry<String, dynamic>>[];
                  final windows = <MapEntry<String, dynamic>>[];
                  final features = <String, List<MapEntry<String, bool>>>{};
                  final keys = entries.keys.where(_appliesHere).toList()..sort();
                  for (final k in keys) {
                    final v = entries[k];
                    if (v is bool) {
                      features
                          .putIfAbsent(k.split('.').first, () => [])
                          .add(MapEntry(k, v));
                    } else if (_isWindowKey(k)) {
                      windows.add(MapEntry(k, v));
                    } else if (v is num) {
                      limits.add(MapEntry(k, v));
                    }
                  }

                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                    children: [
                      _PlanHeader(
                        planName: _firstNonEmpty(ent.planName, info?.planName) ?? '—',
                        planCode: ent.planCode,
                        version: ent.version,
                        status: info?.status ?? LicenseStatus.notActivated,
                        isTrial: info?.isTrial ?? false,
                        expiry: info?.expiryDate,
                        maxOfflineDays:
                            (ent.licenseBlock['maxOfflineDays'] as num?)?.toInt(),
                        lastSync: _lastSync,
                        syncing: _syncing,
                        onSync: _syncNow,
                      ),
                      if (!ent.hasManifest) ...[
                        const SizedBox(height: 16),
                        const _Notice(
                          'No plan details on this device yet. Connect to the '
                          'internet and tap "Sync now".',
                        ),
                      ],
                      if (limits.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        _SectionTitle(
                          'Limits',
                          trailing: TextButton.icon(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const UsageLimitScreen(),
                              ),
                            ),
                            icon: const Icon(Icons.insights_rounded, size: 18),
                            label: const Text('View usage'),
                          ),
                        ),
                        _Card(
                          children: [
                            for (final e in limits)
                              _ValueRow(
                                label: _humanize(e.key),
                                value: _limitText(e.value as num),
                              ),
                          ],
                        ),
                      ],
                      if (windows.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        const _SectionTitle('History & data'),
                        _Card(
                          children: [
                            for (final e in windows)
                              _ValueRow(
                                label: _humanize(e.key),
                                value: _windowText(e.value),
                              ),
                          ],
                        ),
                      ],
                      if (features.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        const _SectionTitle('Features'),
                        for (final group in features.entries) ...[
                          _FeatureGroup(
                            title: _titleCase(group.key),
                            items: group.value,
                          ),
                          const SizedBox(height: 10),
                        ],
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String? _firstNonEmpty(String? a, String? b) {
    if (a != null && a.trim().isNotEmpty) return a.trim();
    if (b != null && b.trim().isNotEmpty) return b.trim();
    return null;
  }

  static bool _isWindowKey(String k) =>
      k.endsWith('_days') || k.contains('history') || k.contains('window');

  /// 0 / negative = unlimited (same semantics as PlanEnforce.withinLimit).
  static String _limitText(num v) => v <= 0 ? 'Unlimited' : '${v.toInt()}';

  static String _windowText(dynamic v) {
    if (v is num) return v <= 0 ? 'All history' : '${v.toInt()} days';
    final n = int.tryParse('$v');
    if (n != null) return n <= 0 ? 'All history' : '$n days';
    return 'All history';
  }
}

String _titleCase(String s) => s
    .replaceAll('_', ' ')
    .split(' ')
    .where((w) => w.isNotEmpty)
    .map((w) => w[0].toUpperCase() + w.substring(1))
    .join(' ');

/// 'billing.tables.max' → 'Billing › Tables'. Drops trailing max/limit tokens.
String _humanize(String key) {
  final parts = key.split('.').where((p) => p.isNotEmpty).toList();
  if (parts.length > 1 &&
      const {'max', 'limit', 'enabled'}.contains(parts.last)) {
    parts.removeLast();
  }
  return parts.map(_titleCase).join(' › ');
}

class _PlanHeader extends StatelessWidget {
  const _PlanHeader({
    required this.planName,
    required this.planCode,
    required this.version,
    required this.status,
    required this.isTrial,
    required this.expiry,
    required this.maxOfflineDays,
    required this.lastSync,
    required this.syncing,
    required this.onSync,
  });

  final String planName;
  final String? planCode;
  final int version;
  final LicenseStatus status;
  final bool isTrial;
  final DateTime? expiry;
  final int? maxOfflineDays;
  final DateTime? lastSync;
  final bool syncing;
  final VoidCallback onSync;

  String _date(DateTime d) {
    final l = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)}/${l.year} ${two(l.hour)}:${two(l.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final statusColor = status == LicenseStatus.active
        ? AppColors.success
        : AppColors.danger;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.divider),
        boxShadow: const [
          BoxShadow(color: AppColors.cardShadow, blurRadius: 16, offset: Offset(0, 6)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.workspace_premium_rounded,
                    color: AppColors.primary, size: 28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      planName,
                      style: GoogleFonts.poppins(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (planCode != null) _Chip(planCode!, AppColors.primary),
                        _Chip(status.label, statusColor),
                        if (isTrial) _Chip('Trial', AppColors.info),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(height: 1, color: AppColors.divider),
          const SizedBox(height: 10),
          _ValueRow(
            label: 'Expires',
            value: expiry == null ? 'Never' : _date(expiry!),
          ),
          if (maxOfflineDays != null)
            _ValueRow(label: 'Works offline for', value: '$maxOfflineDays days'),
          _ValueRow(label: 'Plan version', value: version > 0 ? 'v$version' : '—'),
          _ValueRow(
            label: 'Last synced',
            value: lastSync == null ? 'Never' : _date(lastSync!),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: syncing ? null : onSync,
              icon: syncing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                    )
                  : const Icon(Icons.sync_rounded),
              label: Text(syncing ? 'Syncing…' : 'Sync now'),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Plan changes made by your provider apply on the next sync '
            '(app start, every few hours, or Sync now).',
            style: GoogleFonts.poppins(fontSize: 11.5, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          text,
          style: GoogleFonts.poppins(fontSize: 11.5, fontWeight: FontWeight.w600, color: color),
        ),
      );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                  letterSpacing: 0.4,
                ),
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      );
}

class _Card extends StatelessWidget {
  const _Card({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.divider),
        ),
        child: Column(children: children),
      );
}

class _ValueRow extends StatelessWidget {
  const _ValueRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: GoogleFonts.poppins(fontSize: 13.5, color: AppColors.textSecondary),
              ),
            ),
            Text(
              value,
              style: GoogleFonts.poppins(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ),
      );
}

class _FeatureGroup extends StatelessWidget {
  const _FeatureGroup({required this.title, required this.items});
  final String title;
  final List<MapEntry<String, bool>> items;

  @override
  Widget build(BuildContext context) {
    final on = items.where((e) => e.value).length;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          title: Text(
            title,
            style: GoogleFonts.poppins(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          subtitle: Text(
            '$on of ${items.length} enabled',
            style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecondary),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          children: [
            for (final e in items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      e.value ? Icons.check_circle_rounded : Icons.cancel_rounded,
                      size: 18,
                      color: e.value ? AppColors.success : AppColors.textSecondary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _humanize(e.key),
                        style: GoogleFonts.poppins(
                          fontSize: 13,
                          color: e.value ? AppColors.textPrimary : AppColors.textSecondary,
                        ),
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

class _Notice extends StatelessWidget {
  const _Notice(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.warning.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          text,
          style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textPrimary),
        ),
      );
}
