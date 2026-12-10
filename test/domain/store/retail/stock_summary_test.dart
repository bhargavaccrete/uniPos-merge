import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'package:billberrylite/core/constants/hive_box_names.dart';
import 'package:billberrylite/core/di/service_locator.dart';
import 'package:billberrylite/core/init/hive_init.dart';
import 'package:billberrylite/data/models/restaurant/db/stock_movement_model.dart';
import 'package:billberrylite/data/models/retail/hive_model/product_model_200.dart';
import 'package:billberrylite/data/models/retail/hive_model/variante_model_201.dart';
import 'package:billberrylite/domain/store/retail/product_store.dart';

/// Inventory hub summary: what counts as an item, how stock is valued at cost,
/// and when Bundles & Kits are shown in full.
void main() {
  late Directory tempDir;
  late ProductStore store;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('stock_summary_');
    Hive.init(tempDir.path);
    await HiveInit.registerRetailAdapters();
    await Hive.openBox<ProductModel>(HiveBoxNames.products);
    await Hive.openBox<VarianteModel>(HiveBoxNames.variants);
    await Hive.openBox<StockMovementModel>(
        HiveBoxNames.restaurantStockMovements);
    await Hive.openBox(HiveBoxNames.dayManagementBox);

    await locator.reset();
    store = ProductStore();
    locator.registerSingleton<ProductStore>(store);
  });

  tearDown(() async {
    await locator.reset();
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  const now = '2026-01-01T00:00:00.000';

  Future<void> product(String id, {String? stockMode, double? defaultCost}) =>
      store.addProduct(ProductModel(
        productId: id,
        productName: id,
        category: '',
        hasVariants: false,
        createdAt: now,
        updateAt: now,
        stockMode: stockMode,
        defaultCostPrice: defaultCost,
      ));

  Future<void> variant(
    String id,
    String productId,
    double stock, {
    double? cost,
    String status = 'active',
  }) =>
      store.addVariant(VarianteModel(
        varianteId: id,
        productId: productId,
        sku: id,
        stockQty: stock,
        costPrice: cost,
        createdAt: now,
        status: status,
      ));

  test('values stock at the variant cost, falling back to the product cost',
      () async {
    await product('shoe', defaultCost: 500);
    await variant('uk7', 'shoe', 4, cost: 600); // own cost wins: 2400
    await variant('uk8', 'shoe', 2); // product default: 1000

    final s = store.stockSummary;
    expect(s.items, 2);
    expect(s.valueAtCost, 3400);
    expect(s.outOfStock, 0);
    expect(s.missingCost, 0);
  });

  test('out-of-stock and cost-less items are counted, not valued', () async {
    await product('sock');
    await variant('s', 'sock', 0, cost: 60); // out of stock
    await variant('m', 'sock', 10); // in stock, no cost anywhere

    final s = store.stockSummary;
    expect(s.items, 2);
    expect(s.outOfStock, 1);
    expect(s.missingCost, 1);
    expect(s.valueAtCost, 0);
  });

  test('inactive variants and bundles are left out', () async {
    await product('belt');
    await variant('old', 'belt', 5, cost: 100, status: 'inactive');
    await product('gift', stockMode: 'bundle');
    await variant('gift-v', 'gift', 3, cost: 900);

    final s = store.stockSummary;
    expect(s.items, 0);
    expect(s.valueAtCost, 0);
  });

  test('Bundles & Kits show in full only once a bundle or repack exists',
      () async {
    await product('shoe');
    expect(store.usesBundlesOrKits, isFalse);

    await product('rice-1kg', stockMode: 'repack');
    expect(store.usesBundlesOrKits, isTrue);
  });
}
