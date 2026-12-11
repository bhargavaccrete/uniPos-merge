import 'package:flutter/material.dart';
import 'package:billberrylite/util/common/quantity_format.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:billberrylite/presentation/widget/componets/common/primary_app_bar.dart';
import 'package:billberrylite/presentation/widget/componets/common/settings/common_setting_tiles.dart';
import 'package:billberrylite/presentation/widget/componets/common/app_empty_state.dart';
import 'package:billberrylite/presentation/widget/componets/common/app_status_pill.dart';
import 'package:billberrylite/presentation/widget/componets/common/report_summary_card.dart';
import 'package:billberrylite/presentation/widget/componets/common/report_summary_row.dart';
import 'package:billberrylite/util/color.dart';
import 'package:billberrylite/util/common/app_responsive.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:billberrylite/domain/store/retail/stock_alert_store.dart';
import 'package:billberrylite/domain/services/retail/stock_alert_service.dart';

import '../../../core/di/service_locator.dart';

class StockAlertsScreen extends StatefulWidget {
  const StockAlertsScreen({super.key});

  @override
  State<StockAlertsScreen> createState() => _StockAlertsScreenState();
}

class _StockAlertsScreenState extends State<StockAlertsScreen> {
  late final StockAlertStore _alertStore;

  @override
  void initState() {
    super.initState();
    _alertStore = stockAlertStore;
    _alertStore.refresh();
  }

  /// Threshold picker — the same presets + custom control as Settings, so a
  /// custom value shows as "Custom", selected and pre-filled, instead of
  /// leaving no option selected.
  Future<void> _pickThreshold() async {
    final current = _alertStore.threshold;
    final picked = await showLowStockThresholdPicker(
      context,
      value: current,
      presets: StockAlertService.thresholdOptions,
      allowDecimal: false,
      // Worth saying: a variant with its own minStock ignores this number,
      // so changing it appears to do nothing for those rows.
      subtitle:
          'Flags variants at or below this stock level, unless the '
          'variant sets its own minimum.',
    );
    if (picked == null || picked.toInt() == current) return;
    await _alertStore.setThreshold(picked.toInt());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceLight,
      appBar: buildPrimaryAppBar(
        title: 'Stock Alerts',
        actions: [
          Observer(
            builder: (_) => InkWell(
              onTap: _pickThreshold,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.tune,
                      size: AppResponsive.smallIconSize(context),
                      color: Colors.white,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Alert at ${_alertStore.threshold}',
                      style: GoogleFonts.poppins(
                        fontSize: AppResponsive.bodyFontSize(context),
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      body: AppResponsive.constrainedContent(
        context: context,
        alignment: Alignment.topCenter,
        maxWidth: AppResponsive.maxContentWidth(context),
        child: Observer(
          builder: (_) {
            if (_alertStore.isLoading) {
              return const Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              );
            }

            if (_alertStore.lowStockItems.isEmpty) {
              // AppEmptyState, not ReportEmptyState — this is a dashboard
              // destination, not a report.
              return AppEmptyState(
                icon: Icons.check_circle,
                title: 'All products are well stocked!',
                message: 'No items below threshold of ${_alertStore.threshold}',
              );
            }

            return Column(
              children: [
                // Summary Cards
                _buildSummarySection(context),
                // Alert List
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () => _alertStore.refresh(),
                    child: ListView.builder(
                      padding: AppResponsive.padding(context),
                      itemCount: _alertStore.lowStockItems.length,
                      itemBuilder: (context, index) {
                        final item = _alertStore.lowStockItems[index];
                        return _buildAlertCard(context, item);
                      },
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildSummarySection(BuildContext context) {
    return Observer(
      builder: (_) => Container(
        padding: AppResponsive.padding(context),
        decoration: const BoxDecoration(
          color: AppColors.white,
          border: Border(bottom: BorderSide(color: AppColors.divider)),
        ),
        // ReportSummaryRow instead of a hand-rolled Row of Expandeds: its cards
        // carry the FittedBox that keeps a 3-across band readable on a 360dp
        // phone, which the local version had no answer for.
        child: ReportSummaryRow(
          cards: [
            ReportSummaryCard(
              title: 'Total Alerts',
              value: _alertStore.totalAlerts.toString(),
              icon: Icons.notifications_active,
              color: AppColors.primary,
            ),
            ReportSummaryCard(
              title: 'Critical',
              value: _alertStore.criticalCount.toString(),
              icon: Icons.error,
              color: AppColors.danger,
            ),
            ReportSummaryCard(
              title: 'Out of Stock',
              value: _alertStore.outOfStockCount.toString(),
              icon: Icons.remove_shopping_cart,
              color: Colors.red.shade900,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAlertCard(BuildContext context, Map<String, dynamic> item) {
    // `num` — decimal variants hold a fractional stock.
    final stock = (item['currentStock'] as num?)?.toDouble() ?? 0;
    final isOutOfStock = stock <= 0;
    // The store's rule — a third of THIS row's reorder point — not a flat
    // `stock <= 3`. The flat version disagreed with the Critical tile above,
    // so a variant reordering at 20 with 5 left counted as critical but was
    // painted as merely low.
    final isCritical = _alertStore.isCritical(item);

    Color alertColor;
    IconData alertIcon;
    String alertLabel;

    if (isOutOfStock) {
      alertColor = Colors.red.shade900;
      alertIcon = Icons.remove_shopping_cart;
      alertLabel = 'OUT OF STOCK';
    } else if (isCritical) {
      alertColor = AppColors.danger;
      alertIcon = Icons.warning_amber;
      alertLabel = 'CRITICAL';
    } else {
      // Deeper amber than `warning`: the stock number is drawn in this
      // colour, and the light yellow is hard to read on white.
      alertColor = AppColors.accent;
      alertIcon = Icons.info_outline;
      alertLabel = 'LOW STOCK';
    }

    final variantInfo = _buildVariantDescription(item);
    final barcode = item['barcode']?.toString() ?? '';
    final reorderPoint = (item['reorderPoint'] as num?)?.toDouble() ??
        _alertStore.threshold.toDouble();

    // White card, neutral border, severity shown once by a thin left stripe,
    // the pill and the stock number — not a coloured border, shadow and tint
    // on every row, which turned a list of low items all orange.
    return Container(
      margin: EdgeInsets.only(bottom: AppResponsive.smallSpacing(context)),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(
          AppResponsive.borderRadius(context),
        ),
        border: Border.all(color: AppColors.divider),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: alertColor),
            Expanded(
              child: Padding(
                padding: AppResponsive.cardPadding(context),
                child: Row(
                  children: [
                    Icon(
                      alertIcon,
                      color: alertColor,
                      size: AppResponsive.iconSize(context),
                    ),
                    SizedBox(width: AppResponsive.mediumSpacing(context)),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item['productName'] ?? 'Unknown Product',
                            style: GoogleFonts.poppins(
                              fontSize: AppResponsive.bodyFontSize(context),
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (variantInfo.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              variantInfo,
                              style: GoogleFonts.poppins(
                                fontSize: AppResponsive.smallFontSize(context),
                                color: AppColors.textSecondary,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                          if (barcode.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              barcode,
                              style: GoogleFonts.poppins(
                                fontSize: AppResponsive.captionFontSize(context),
                                color: AppColors.textSecondary.withValues(alpha: 0.75),
                              ),
                            ),
                          ],
                          const SizedBox(height: 6),
                          AppStatusPill(
                            label: alertLabel,
                            color: alertColor,
                            dense: true,
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: AppResponsive.smallSpacing(context)),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          formatQty(stock),
                          style: GoogleFonts.poppins(
                            fontSize: AppResponsive.headingFontSize(context),
                            fontWeight: FontWeight.w700,
                            color: alertColor,
                            height: 1.1,
                          ),
                        ),
                        Text(
                          'left',
                          style: GoogleFonts.poppins(
                            fontSize: AppResponsive.captionFontSize(context),
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'alert at ${formatQty(reorderPoint)}',
                          style: GoogleFonts.poppins(
                            fontSize: AppResponsive.captionFontSize(context),
                            color: AppColors.textSecondary.withValues(alpha: 0.75),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _buildVariantDescription(Map<String, dynamic> item) {
    final parts = <String>[];

    // Every configured attribute, not just the three legacy columns.
    final label =
        (item['variantLabel'] as String?) ??
        attributeStore.describeAttributes(
          null,
          size: item['size']?.toString(),
          color: item['color']?.toString(),
          weight: item['weight']?.toString(),
        );
    if (label.isNotEmpty) {
      parts.add(label);
    }
    return parts.join(' | ');
  }
}
