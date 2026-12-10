import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:intl/intl.dart';
import 'package:billberrylite/util/color.dart';
import 'package:billberrylite/presentation/widget/componets/common/app_dialog.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../data/models/restaurant/db/table_Model_311.dart';
import '../../../../domain/services/restaurant/notification_service.dart';
import '../start order/cart/cart.dart';
import '../start order/startorder.dart';
import '../../../../util/common/currency_helper.dart';
import 'package:billberrylite/util/common/decimal_settings.dart';
import 'package:billberrylite/util/common/app_responsive.dart';
import 'package:billberrylite/presentation/widget/componets/common/app_text_field.dart';
import 'package:billberrylite/presentation/widget/componets/common/primary_app_bar.dart';
import '../../../../core/plan/entitlement_keys.dart';
import '../../../../core/plan/plan_guard.dart';

class TableScreen extends StatefulWidget {
  final bool? isfromcart;
  const TableScreen({super.key, this.isfromcart = false});

  @override
  State<TableScreen> createState() => _TableScreenState();
}

class _TableScreenState extends State<TableScreen> {
  @override
  void initState() {
    super.initState();
    tableStore.loadTables();
  }

  // ── Add ────────────────────────────────────────────────────────────────────

  void _addTable() {
    // Plan gate — table creation flag + table cap (shows the upgrade sheet).
    if (!PlanGuard.allowedOr(
      context,
      EntKeys.billingTablesCreate,
      featureName: 'Table creation',
    )) {
      return;
    }
    if (!PlanGuard.withinLimitOr(
      context,
      EntKeys.billingTablesMax,
      tableStore.tables.length,
      unit: 'tables',
    )) {
      return;
    }
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AppDialogShell(
        title: 'Add New Table',
        subtitle: 'Create a table for dine-in orders',
        accent: AppColors.primary,
        icon: Icons.table_restaurant_rounded,
        body: AppTextField(
          controller: controller,
          hint: 'Enter Table Name',
          icon: Icons.table_restaurant_outlined,
        ),
        actions: [
          appDialogCancelButton(ctx),
          SizedBox(width: AppResponsive.mediumSpacing(context)),
          appDialogPrimaryButton(
            label: 'Add',
            onPressed: () async {
              final name = controller.text.trim();
              if (name.isEmpty) return;
              final added = await tableStore.addTable(TableModel(id: name));
              if (!added) {
                // Dialog stays open so the name can be corrected.
                NotificationService.instance.showError(
                    tableStore.errorMessage ?? 'Could not add the table.');
                return;
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  // ── Long-press action sheet ─────────────────────────────────────────────────

  void _showTableActions(TableModel table) {
    final isOccupied =
        table.status != 'Available' && table.status != 'Reserved';

    // Resolve status color for the chip in the header
    Color statusColor;
    if (isOccupied) {
      statusColor = AppColors.danger;
    } else if (table.status == 'Reserved') {
      statusColor = AppColors.warning;
    } else {
      statusColor = AppColors.success;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle
            Container(
              width: 40,
              height: 4,
              margin: EdgeInsets.only(
                top: AppResponsive.mediumSpacing(context),
                bottom: AppResponsive.smallSpacing(context),
              ),
              decoration: BoxDecoration(
                color: AppColors.divider,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            // Header
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppResponsive.largeSpacing(context),
                vertical: AppResponsive.smallSpacing(context),
              ),
              child: Row(
                children: [
                  Text(
                    'Table ${table.id}',
                    style: GoogleFonts.poppins(
                      fontSize: AppResponsive.subheadingFontSize(context),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Spacer(),
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: AppResponsive.smallSpacing(context),
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(
                        AppResponsive.smallBorderRadius(context),
                      ),
                    ),
                    child: Text(
                      table.status,
                      style: GoogleFonts.poppins(
                        fontSize: AppResponsive.smallFontSize(context),
                        fontWeight: FontWeight.w600,
                        color: statusColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1),

            // Reserve / Unreserve (only for non-occupied tables)
            if (!isOccupied)
              ListTile(
                leading: Icon(
                  table.status == 'Reserved'
                      ? Icons.event_available_outlined
                      : Icons.event_seat_outlined,
                  color: AppColors.warning,
                ),
                title: Text(
                  table.status == 'Reserved'
                      ? 'Mark as Available'
                      : 'Reserve Table',
                  style: GoogleFonts.poppins(),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  final newStatus = table.status == 'Reserved'
                      ? 'Available'
                      : 'Reserved';
                  await tableStore.updateTableStatus(table.id, newStatus);
                  NotificationService.instance.showSuccess(
                    'Table ${table.id} is now $newStatus',
                  );
                },
              ),

            // Rename
            ListTile(
              leading: Icon(Icons.edit_outlined, color: AppColors.primary),
              title: Text('Rename Table', style: GoogleFonts.poppins()),
              onTap: () {
                Navigator.pop(ctx);
                _renameTable(table);
              },
            ),

            // Delete
            ListTile(
              enabled: !isOccupied,
              leading: Icon(
                Icons.delete_outline,
                color: isOccupied ? AppColors.textSecondary : AppColors.danger,
              ),
              title: Text(
                'Delete Table',
                style: GoogleFonts.poppins(
                  color: isOccupied
                      ? AppColors.textSecondary
                      : AppColors.danger,
                ),
              ),
              subtitle: isOccupied
                  ? Text(
                      'Cannot delete an occupied table',
                      style: GoogleFonts.poppins(
                        fontSize: AppResponsive.captionFontSize(context),
                        color: AppColors.textSecondary,
                      ),
                    )
                  : null,
              onTap: isOccupied
                  ? null
                  : () {
                      Navigator.pop(ctx);
                      _deleteTable(table);
                    },
            ),
            SizedBox(height: AppResponsive.smallSpacing(context)),
          ],
        ),
      ),
    );
  }

  // ── Rename ─────────────────────────────────────────────────────────────────

  void _renameTable(TableModel table) {
    final controller = TextEditingController(text: table.id);
    showDialog(
      context: context,
      builder: (ctx) => AppDialogShell(
        title: 'Rename Table',
        subtitle: 'Currently "${table.id}"',
        accent: AppColors.primary,
        icon: Icons.drive_file_rename_outline_rounded,
        body: AppTextField(
          controller: controller,
          hint: 'Enter new table name',
          icon: Icons.table_restaurant_outlined,
        ),
        actions: [
          appDialogCancelButton(ctx),
          SizedBox(width: AppResponsive.mediumSpacing(context)),
          appDialogPrimaryButton(
            label: 'Rename',
            onPressed: () async {
              final newName = controller.text.trim();
              if (newName.isEmpty || newName == table.id) {
                Navigator.pop(ctx);
                return;
              }
              final exists = tableStore.nameTaken(newName, exceptId: table.id) ||
                  await tableStore.tableExists(newName);
              if (exists) {
                if (ctx.mounted) {
                  NotificationService.instance.showError(
                    'Table "$newName" already exists.',
                  );
                }
                return;
              }
              // Rename = delete old + add new with same status/capacity
              await tableStore.deleteTable(table.id);
              await tableStore.addTable(
                TableModel(
                  id: newName,
                  status: table.status,
                  tableCapacity: table.tableCapacity,
                ),
              );
              if (ctx.mounted) Navigator.pop(ctx);
              NotificationService.instance.showSuccess(
                'Table renamed to "$newName"',
              );
            },
          ),
        ],
      ),
    );
  }

  // ── Delete ──────────────────────────────────────────────────────────────────

  Future<void> _deleteTable(TableModel table) async {
    final ok = await showAppConfirmDialog(
      context: context,
      title: 'Delete Table',
      message: 'Delete "${table.id}"? This action cannot be undone.',
      confirmLabel: 'Delete',
      accent: AppColors.danger,
      icon: Icons.delete_rounded,
    );
    if (ok) {
      await tableStore.deleteTable(table.id);
      NotificationService.instance.showSuccess('Table "${table.id}" deleted.');
    }
  }

  // ── Build ───────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isTablet = !AppResponsive.isMobile(context);
    // Short desktop (Landi C20 Pro): Add Table in the app bar, a slim legend
    // and a denser grid so far more tables fit on one screen.
    final compact = AppResponsive.isCompactHeight(context);

    return Scaffold(
      backgroundColor: AppColors.surfaceLight,

      appBar: widget.isfromcart == true
          ? buildPrimaryAppBar(
              title: 'Select Table',
              titleFontSize: AppResponsive.getValue(
                context,
                mobile: 18,
                tablet: 20,
              ),
              centerTitle: false,
              leading: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => Navigator.pop(context),
              ),
              actions: compact
                  ? [
                      Padding(
                        padding: EdgeInsets.only(
                          right: AppResponsive.mediumSpacing(context),
                        ),
                        child: TextButton.icon(
                          onPressed: _addTable,
                          style: TextButton.styleFrom(
                            backgroundColor: Colors.white.withValues(
                              alpha: 0.14,
                            ),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: Icon(
                            Icons.add,
                            size: AppResponsive.smallIconSize(context),
                          ),
                          label: Text(
                            'Add Table',
                            style: GoogleFonts.poppins(
                              fontSize: AppResponsive.bodyFontSize(context),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ]
                  : null,
            )
          : null,
      body: AppResponsive.constrainedContent(
        context: context,
        maxWidth: AppResponsive.maxContentWidth(context),
        alignment: Alignment.topCenter,
        child: Column(
          children: [
            // Header: Title + Add Table + Legend
            Container(
              padding: compact
                  ? EdgeInsets.symmetric(
                      horizontal: AppResponsive.mediumSpacing(context),
                      vertical: AppResponsive.smallSpacing(context),
                    )
                  : AppResponsive.padding(context),
              color: AppColors.white,
              child: Column(
                children: [
                  // Title row with table count and Add button
                  if (widget.isfromcart != true)
                    Padding(
                      padding: EdgeInsets.only(
                        bottom: AppResponsive.getValue(
                          context,
                          mobile: 12,
                          tablet: 16,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.table_restaurant,
                            color: AppColors.tablesTab,
                            size: AppResponsive.getValue(
                              context,
                              mobile: 22,
                              tablet: 26,
                            ),
                          ),
                          AppResponsive.horizontalSpace(
                            context,
                            size: SpacingSize.small,
                          ),
                          Text(
                            'Tables',
                            style: GoogleFonts.poppins(
                              fontWeight: FontWeight.w700,
                              fontSize: AppResponsive.getValue(
                                context,
                                mobile: 18,
                                tablet: 22,
                              ),
                              color: AppColors.textPrimary,
                            ),
                          ),
                          AppResponsive.horizontalSpace(
                            context,
                            size: SpacingSize.small,
                          ),
                          Observer(
                            builder: (_) => Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: AppResponsive.smallSpacing(context),
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.tablesTab.withOpacity(0.12),
                                borderRadius: BorderRadius.circular(
                                  AppResponsive.borderRadius(context),
                                ),
                              ),
                              child: Text(
                                '${tableStore.tables.length}',
                                style: GoogleFonts.poppins(
                                  fontWeight: FontWeight.w600,
                                  fontSize: AppResponsive.smallFontSize(
                                    context,
                                  ),
                                  color: AppColors.tablesTab,
                                ),
                              ),
                            ),
                          ),
                          Spacer(),
                          GestureDetector(
                            onTap: _addTable,
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: AppResponsive.getValue(
                                  context,
                                  mobile: 14,
                                  tablet: 18,
                                ),
                                vertical: AppResponsive.getValue(
                                  context,
                                  mobile: 8,
                                  tablet: 10,
                                ),
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.tablesTab,
                                borderRadius: BorderRadius.circular(10),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.tablesTab.withOpacity(0.3),
                                    blurRadius: 6,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.add,
                                    color: AppColors.white,
                                    size: AppResponsive.smallIconSize(context),
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'Add Table',
                                    style: GoogleFonts.poppins(
                                      color: AppColors.white,
                                      fontSize: AppResponsive.getValue(
                                        context,
                                        mobile: 13,
                                        tablet: 14,
                                      ),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  // Full-width Add Table button when opened from cart (no title
                  // row); in the app bar instead on a compact screen.
                  if (widget.isfromcart == true && !compact)
                    Padding(
                      padding: EdgeInsets.only(
                        bottom: AppResponsive.getValue(
                          context,
                          mobile: 12,
                          tablet: 16,
                        ),
                      ),
                      child: GestureDetector(
                        onTap: _addTable,
                        child: Container(
                          width: double.infinity,
                          padding: EdgeInsets.symmetric(
                            vertical: AppResponsive.getValue(
                              context,
                              mobile: 14,
                              tablet: 16,
                            ),
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.tablesTab,
                            borderRadius: BorderRadius.circular(
                              AppResponsive.borderRadius(context),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.tablesTab.withOpacity(0.3),
                                blurRadius: 8,
                                offset: Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.add,
                                color: AppColors.white,
                                size: AppResponsive.iconSize(context),
                              ),
                              SizedBox(width: 6),
                              Text(
                                'Add Table',
                                style: GoogleFonts.poppins(
                                  color: AppColors.white,
                                  fontSize: AppResponsive.getValue(
                                    context,
                                    mobile: 15,
                                    tablet: 16,
                                  ),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _buildLegendItem(
                        AppColors.success,
                        'Available',
                        isTablet,
                      ),
                      _buildLegendItem(AppColors.warning, 'Reserved', isTablet),
                      _buildLegendItem(AppColors.danger, 'Occupied', isTablet),
                    ],
                  ),
                ],
              ),
            ),

            // Tables Grid
            Expanded(
              child: Observer(
                builder: (_) {
                  if (tableStore.isLoading && tableStore.tables.isEmpty) {
                    return Center(child: CircularProgressIndicator());
                  }

                  if (tableStore.tables.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.table_restaurant_outlined,
                            size: AppResponsive.getValue(
                              context,
                              mobile: 64.0,
                              tablet: 76.0,
                              desktop: 88.0,
                            ),
                            color: AppColors.divider,
                          ),
                          SizedBox(height: AppResponsive.largeSpacing(context)),
                          Text(
                            'No tables found.',
                            style: GoogleFonts.poppins(
                              fontWeight: FontWeight.w500,
                              fontSize: AppResponsive.subheadingFontSize(
                                context,
                              ),
                              color: AppColors.textSecondary,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Add one to get started.',
                            style: GoogleFonts.poppins(
                              fontWeight: FontWeight.w400,
                              fontSize: AppResponsive.bodyFontSize(context),
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  final allTables = tableStore.tables;
                  final crossAxisCount = compact
                      ? 6
                      : AppResponsive.gridColumns(
                          context,
                          mobile: 2,
                          tablet: 4,
                          desktop: 4,
                        );

                  return GridView.builder(
                    padding: AppResponsive.padding(context),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      crossAxisSpacing: AppResponsive.gridSpacing(context),
                      mainAxisSpacing: AppResponsive.gridSpacing(context),
                      // Fixed height when compact: fits the occupied card's
                      // amount, guest and time lines.
                      mainAxisExtent: compact ? 140 : null,
                      childAspectRatio: AppResponsive.getValue(
                        context,
                        mobile: 1.0,
                        tablet: 1.0,
                        desktop: 1.0,
                      ),
                    ),
                    itemCount: allTables.length,
                    itemBuilder: (context, index) {
                      final table = allTables[index];

                      // Show customer name from the linked active order (if any)
                      final activeOrder = orderStore.getActiveOrderByTableId(
                        table.id,
                      );
                      final customerName =
                          activeOrder?.customerName?.isNotEmpty == true
                          ? activeOrder!.customerName!
                          : null;

                      return TableCard(
                        table: table,
                        customerName: customerName,
                        onLongPress: () => _showTableActions(table),
                        onTap: () {
                          final isOccupied =
                              table.status == 'Processing' ||
                              table.status == 'Cooking' ||
                              table.status == 'Running' ||
                              table.status == 'Ready' ||
                              table.status == 'Served';

                          if (isOccupied) {
                            // Open active order in cart
                            if (activeOrder != null) {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => CartScreen(
                                    existingOrder: activeOrder,
                                    selectedTableNo: table.id,
                                  ),
                                ),
                              );
                            } else {
                              // Orphaned table — status is occupied but no order exists
                              showDialog(
                                context: context,
                                builder: (ctx) => AppDialogShell(
                                  title: 'No Active Order',
                                  subtitle:
                                      'Table "${table.id}" is marked ${table.status} but has no linked order.',
                                  accent: AppColors.warning,
                                  icon: Icons.warning_amber_rounded,
                                  body: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'This can happen if an order was cleared unexpectedly. Reset the table to free it for new orders, or delete it.',
                                        style: GoogleFonts.poppins(
                                          fontSize: AppResponsive.smallFontSize(
                                            context,
                                          ),
                                          height: 1.5,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                      SizedBox(
                                        height: AppResponsive.mediumSpacing(
                                          context,
                                        ),
                                      ),
                                      SizedBox(
                                        width: double.infinity,
                                        child: OutlinedButton.icon(
                                          onPressed: () async {
                                            Navigator.pop(ctx);
                                            await tableStore.deleteTable(
                                              table.id,
                                            );
                                            NotificationService.instance
                                                .showSuccess(
                                                  'Table "${table.id}" deleted.',
                                                );
                                          },
                                          icon: Icon(
                                            Icons.delete_outline,
                                            size: AppResponsive.smallIconSize(
                                              context,
                                            ),
                                            color: AppColors.danger,
                                          ),
                                          label: Text(
                                            'Delete Table',
                                            style: GoogleFonts.poppins(
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.danger,
                                            ),
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            side: BorderSide(
                                              color: AppColors.danger
                                                  .withOpacity(0.4),
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 12,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  actions: [
                                    appDialogCancelButton(ctx),
                                    SizedBox(
                                      width: AppResponsive.mediumSpacing(
                                        context,
                                      ),
                                    ),
                                    appDialogPrimaryButton(
                                      label: 'Reset to Available',
                                      onPressed: () async {
                                        Navigator.pop(ctx);
                                        await tableStore.updateTableStatus(
                                          table.id,
                                          'Available',
                                        );
                                        NotificationService.instance.showSuccess(
                                          'Table "${table.id}" reset to Available.',
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              );
                            }
                          } else {
                            // Available or Reserved — start a new order
                            if (widget.isfromcart == true) {
                              Navigator.pop(context, table.id);
                            } else {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      Startorder(newOrderForTableId: table.id),
                                ),
                              );
                            }
                          }
                        },
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLegendItem(Color color, String text, bool isTablet) {
    return Row(
      children: [
        Container(
          width: AppResponsive.getValue(context, mobile: 12, tablet: 14),
          height: AppResponsive.getValue(context, mobile: 12, tablet: 14),
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        AppResponsive.horizontalSpace(context, size: SpacingSize.small),
        Text(
          text,
          style: GoogleFonts.poppins(
            color: color,
            fontWeight: FontWeight.w600,
            fontSize: AppResponsive.getValue(context, mobile: 13, tablet: 15),
          ),
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// TABLE CARD
// ═══════════════════════════════════════════════════════════════════════════

class TableCard extends StatelessWidget {
  final TableModel table;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final String? customerName;

  const TableCard({
    super.key,
    required this.table,
    required this.onTap,
    this.onLongPress,
    this.customerName,
  });

  String _formatOrderTime(String? timestamp) {
    if (timestamp == null || timestamp.isEmpty) return '';
    try {
      final dateTime = DateTime.parse(timestamp);
      final now = DateTime.now();
      final difference = now.difference(dateTime);
      if (difference.inMinutes < 60) return '${difference.inMinutes}m ago';
      if (difference.inHours < 24) return '${difference.inHours}h ago';
      return DateFormat('hh:mm a').format(dateTime);
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final Color statusColor;
    switch (table.status) {
      case 'Processing':
      case 'Cooking':
      case 'Running':
      case 'Ready':
      case 'Served':
        statusColor = AppColors.danger;
        break;
      case 'Reserved':
        statusColor = AppColors.warning;
        break;
      default: // Available
        statusColor = AppColors.success;
    }

    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(
            AppResponsive.borderRadius(context),
          ),
          border: Border.all(color: statusColor, width: 2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // Main card content
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: AppResponsive.smallSpacing(context),
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      height: AppResponsive.getValue(
                        context,
                        mobile: 32,
                        tablet: 36,
                      ),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            table.id,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: AppResponsive.getValue(
                                context,
                                mobile: 20,
                                tablet: 24,
                              ),
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (table.status != 'Available') ...[
                    SizedBox(
                      height: AppResponsive.getValue(
                        context,
                        mobile: 8.0,
                        tablet: 12.0,
                      ),
                    ),
                    Text(
                      '${CurrencyHelper.currentSymbol}${DecimalSettings.formatAmount(table.currentOrderTotal ?? 0.0)}',
                      style: GoogleFonts.poppins(
                        fontSize: AppResponsive.getValue(
                          context,
                          mobile: 16,
                          tablet: 18,
                        ),
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    SizedBox(
                      height: AppResponsive.getValue(
                        context,
                        mobile: 4.0,
                        tablet: 8.0,
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.person,
                          size: AppResponsive.smallIconSize(context),
                          color: AppColors.textSecondary,
                        ),
                        AppResponsive.horizontalSpace(
                          context,
                          size: SpacingSize.small,
                        ),
                        Text(
                          customerName ?? 'Guest',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            color: AppColors.textSecondary,
                            fontSize: AppResponsive.smallFontSize(context),
                          ),
                        ),
                      ],
                    ),
                    if (table.timeStamp != null &&
                        table.timeStamp!.isNotEmpty) ...[
                      SizedBox(
                        height: AppResponsive.getValue(
                          context,
                          mobile: 4.0,
                          tablet: 8.0,
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.access_time,
                            size: AppResponsive.smallIconSize(context),
                            color: AppColors.textSecondary,
                          ),
                          AppResponsive.horizontalSpace(
                            context,
                            size: SpacingSize.small,
                          ),
                          Text(
                            _formatOrderTime(table.timeStamp),
                            style: GoogleFonts.poppins(
                              color: AppColors.textSecondary,
                              fontSize: AppResponsive.smallFontSize(context),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ],
              ),
            ),

            // Status label badge over the top border
            Positioned(
              top: -12,
              left: 20,
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: AppResponsive.getValue(
                    context,
                    mobile: 10,
                    tablet: 12,
                  ),
                  vertical: AppResponsive.getValue(
                    context,
                    mobile: 4,
                    tablet: 6,
                  ),
                ),
                decoration: BoxDecoration(
                  color: statusColor,
                  borderRadius: BorderRadius.circular(
                    AppResponsive.smallBorderRadius(context),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: statusColor.withOpacity(0.3),
                      blurRadius: 4,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Text(
                  table.status,
                  style: GoogleFonts.poppins(
                    color: AppColors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: AppResponsive.smallFontSize(context),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
