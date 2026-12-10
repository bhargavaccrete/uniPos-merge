import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:billberrylite/core/di/service_locator.dart';
import 'package:billberrylite/domain/services/retail/expiry_alert_service.dart';

import 'package:billberrylite/core/plan/plan_guard.dart';
import 'package:billberrylite/core/plan/retail_entitlement_keys.dart';
import 'package:billberrylite/domain/services/retail/stock_adjustment_service.dart';
import 'package:billberrylite/presentation/screens/retail/assemble_kit_screen.dart';
import 'package:billberrylite/presentation/screens/retail/bundles_screen.dart';
import 'package:billberrylite/presentation/screens/retail/expiry_alerts_screen.dart';
import 'package:billberrylite/presentation/screens/retail/product_management_screen.dart';
import 'package:billberrylite/presentation/screens/retail/stock_alerts_screen.dart';
import 'package:billberrylite/presentation/screens/retail/stock_take_list_screen.dart';
import 'package:billberrylite/presentation/widget/componets/common/money_scope.dart';
import 'package:billberrylite/presentation/widget/componets/common/primary_app_bar.dart';
import 'package:billberrylite/domain/store/retail/product_store.dart';
import 'package:billberrylite/util/color.dart';
import 'package:billberrylite/util/common/app_responsive.dart';
import 'package:billberrylite/util/restaurant/restaurant_session.dart';

/// One entrance for every stock task. Each tile opens an existing screen —
/// the hub owns no logic, only navigation, the per-tile gates and the alert
/// counts (read from the same store/service the alert screens use, so the
/// badge and the list behind it always agree). With anything to act on, the
/// Alerts section moves to the top.
///
/// The home card already applied the `inventory` role and plan key; tiles that
/// write stock additionally need `inventoryAdjust`, and Stock Levels needs
/// `catalog` because it opens the Products hub.
class InventoryHubScreen extends StatefulWidget {
  const InventoryHubScreen({super.key});

  @override
  State<InventoryHubScreen> createState() => _InventoryHubScreenState();
}

class _InventoryHubScreenState extends State<InventoryHubScreen> {
  @override
  void initState() {
    super.initState();
    stockAlertStore.refresh();
  }

  /// Any task can change stock, so recount the low-stock alerts on return.
  /// Expiry needs no refresh: its count is derived live from productStore.
  Future<void> _push(BuildContext context, Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (mounted) stockAlertStore.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final canAdjust = StockAdjustmentService.canAdjust;

    return Scaffold(
      backgroundColor: AppColors.surfaceLight,
      appBar: buildPrimaryAppBar(title: 'Inventory'),
      body: MoneyScope(
        child: AppResponsive.constrainedContent(
          context: context,
          alignment: Alignment.topCenter,
          child: Observer(
            builder: (_) {
              final stockCount = stockAlertStore.totalAlerts;
              // Read the catalogue so a stock/expiry edit re-runs this builder
              // (same reason expiry_alerts_screen reads these two lengths).
              productStore.products.length;
              productStore.variants.length;
              final expiryCount = ExpiryAlertService.alertCount();
              final alertsFirst = stockCount + expiryCount > 0;
              final alerts = _alertsSection(context, stockCount, expiryCount);

              final usesKits = productStore.usesBundlesOrKits;

              return ListView(
                padding: AppResponsive.padding(context),
                children: [
                  // Cost figures are catalogue data — same gate as Stock Levels.
                  if (RestaurantSession.canAccess('catalog'))
                    _summaryStrip(context, productStore.stockSummary),
                  if (alertsFirst) ...alerts,
                  _sectionHeader(context, 'STOCK'),
                  if (RestaurantSession.canAccess('catalog'))
                    _tile(
                      context,
                      icon: Icons.inventory_2_rounded,
                      title: 'Stock Levels',
                      subtitle: 'View stock, adjust counts, see stock history',
                      color: Colors.amber.shade700,
                      onTap: () =>
                          _push(context, const ProductManagementScreen()),
                    ),
                  if (canAdjust)
                    _tile(
                      context,
                      icon: Icons.fact_check_outlined,
                      title: 'Stock Takes',
                      subtitle: 'Count shelves and apply the variance',
                      color: Colors.blue,
                      onTap: () {
                        if (!PlanGuard.allowedOr(
                          context,
                          RetailEntKeys.inventoryStockTake,
                          featureName: 'Stock Take',
                        )) {
                          return;
                        }
                        _push(context, const StockTakeListScreen());
                      },
                    ),
                  // Unused by most shops (footwear, clothing): until the first
                  // bundle/repack product exists, one link instead of two tiles.
                  if (canAdjust && !usesKits) _setupKitsLink(context),
                  if (canAdjust && usesKits) ...[
                    _sectionHeader(context, 'BUNDLES & KITS'),
                    _tile(
                      context,
                      icon: Icons.inventory_rounded,
                      title: 'Assemble Kit',
                      subtitle: 'Build repack/kit units from their components',
                      color: Colors.teal,
                      onTap: () => _push(context, const AssembleKitScreen()),
                    ),
                    _tile(
                      context,
                      icon: Icons.widgets_outlined,
                      title: 'Bundles',
                      subtitle: 'Bundles and kits with available-to-sell',
                      color: Colors.indigo,
                      onTap: () => _push(context, const BundlesScreen()),
                    ),
                  ],
                  if (!alertsFirst) ...alerts,
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  List<Widget> _alertsSection(
    BuildContext context,
    int stockCount,
    int expiryCount,
  ) {
    return [
      _sectionHeader(context, 'ALERTS'),
      _tile(
        context,
        icon: Icons.notifications_active_rounded,
        title: 'Stock Alerts',
        subtitle: 'Items at or below their reorder point',
        color: Colors.deepOrange,
        count: stockCount,
        onTap: () => _push(context, const StockAlertsScreen()),
      ),
      _tile(
        context,
        icon: Icons.event_busy_rounded,
        title: 'Expiry Alerts',
        subtitle: 'Expired and soon-to-expire items',
        color: AppColors.danger,
        count: expiryCount,
        onTap: () => _push(context, const ExpiryAlertsScreen()),
      ),
    ];
  }

  Widget _summaryStrip(BuildContext context, StockSummary summary) {
    Widget cell(String value, String label, {Color? color}) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.poppins(
              fontSize: AppResponsive.subheadingFontSize(context),
              fontWeight: FontWeight.w700,
              color: color ?? AppColors.textPrimary,
            ),
          ),
          Text(
            label,
            style: GoogleFonts.poppins(
              fontSize: AppResponsive.captionFontSize(context),
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );

    return Container(
      margin: EdgeInsets.only(bottom: AppResponsive.mediumSpacing(context)),
      padding: EdgeInsets.all(AppResponsive.mediumSpacing(context)),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(
          AppResponsive.borderRadius(context),
        ),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        children: [
          Row(
            children: [
              cell('${summary.items}', 'Items'),
              cell(formatMoney(summary.valueAtCost), 'Stock value (cost)'),
              cell(
                '${summary.outOfStock}',
                'Out of stock',
                color: summary.outOfStock > 0 ? AppColors.danger : null,
              ),
            ],
          ),
          if (summary.missingCost > 0) ...[
            SizedBox(height: AppResponsive.smallSpacing(context)),
            Text(
              '${summary.missingCost} in-stock item'
              '${summary.missingCost == 1 ? ' has' : 's have'} no cost price '
              '— not counted in the value',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: AppResponsive.captionFontSize(context),
                color: Colors.orange.shade800,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _setupKitsLink(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => _push(context, const BundlesScreen()),
        icon: Icon(
          Icons.widgets_outlined,
          size: AppResponsive.smallIconSize(context),
        ),
        label: Text(
          'Set up bundles & kits',
          style: GoogleFonts.poppins(
            fontSize: AppResponsive.smallFontSize(context),
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _countBadge(BuildContext context, int count) {
    final hasAlerts = count > 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: hasAlerts
            ? AppColors.danger
            : AppColors.success.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        hasAlerts ? '$count' : 'All good',
        style: GoogleFonts.poppins(
          fontSize: AppResponsive.captionFontSize(context),
          fontWeight: FontWeight.w600,
          color: hasAlerts ? AppColors.white : AppColors.success,
        ),
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String title) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 4,
        vertical: AppResponsive.smallSpacing(context),
      ),
      child: Text(
        title,
        style: GoogleFonts.poppins(
          fontSize: AppResponsive.captionFontSize(context),
          fontWeight: FontWeight.w600,
          color: AppColors.textSecondary,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _tile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,

    /// Alert tiles only: a red count when > 0, "All good" at 0.
    int? count,
  }) {
    return Container(
      margin: EdgeInsets.only(bottom: AppResponsive.mediumSpacing(context)),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(
          AppResponsive.borderRadius(context),
        ),
        border: Border.all(color: AppColors.divider),
      ),
      child: ListTile(
        onTap: onTap,
        leading: Container(
          padding: EdgeInsets.all(AppResponsive.smallSpacing(context)),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(
              AppResponsive.smallBorderRadius(context),
            ),
          ),
          child: Icon(
            icon,
            color: color,
            size: AppResponsive.iconSize(context),
          ),
        ),
        title: Text(
          title,
          style: GoogleFonts.poppins(
            fontSize: AppResponsive.bodyFontSize(context),
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: GoogleFonts.poppins(
            fontSize: AppResponsive.captionFontSize(context),
            color: AppColors.textSecondary,
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (count != null) _countBadge(context, count),
            const Icon(Icons.chevron_right, color: AppColors.textSecondary),
          ],
        ),
      ),
    );
  }
}
