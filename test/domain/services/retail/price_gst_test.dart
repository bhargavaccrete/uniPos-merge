import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:billberrylite/core/constants/hive_box_names.dart';
import 'package:billberrylite/core/di/service_locator.dart';
import 'package:billberrylite/core/init/hive_init.dart';
import 'package:billberrylite/data/models/common/business_details.dart';
import 'package:billberrylite/data/models/common/customer_model_125.dart';
import 'package:billberrylite/data/models/restaurant/db/stock_movement_model.dart';
import 'package:billberrylite/data/models/retail/hive_model/attribute_model_219.dart';
import 'package:billberrylite/data/models/retail/hive_model/attribute_value_model_220.dart';
import 'package:billberrylite/data/models/retail/hive_model/billing_tab_model_173.dart';
import 'package:billberrylite/data/models/retail/hive_model/bundle_model.dart';
import 'package:billberrylite/data/models/retail/hive_model/cart_model_202.dart';
import 'package:billberrylite/data/models/retail/hive_model/product_attribute_model_221.dart';
import 'package:billberrylite/data/models/retail/hive_model/product_model_200.dart';
import 'package:billberrylite/data/models/retail/hive_model/variante_model_201.dart';
import 'package:billberrylite/data/repositories/business_details_repository.dart';
import 'package:billberrylite/data/repositories/common/customer_repository.dart';
import 'package:billberrylite/data/repositories/retail/bundle_repository.dart';
import 'package:billberrylite/data/repositories/retail/cart_repository.dart';
import 'package:billberrylite/data/repositories/retail/variant_repository.dart';
import 'package:billberrylite/domain/services/restaurant/cart_calculation_service.dart';
import 'package:billberrylite/domain/services/retail/auth_service.dart';
import 'package:billberrylite/domain/services/retail/gst_service.dart';
import 'package:billberrylite/domain/services/retail/price_gst_rule.dart';
import 'package:billberrylite/domain/services/retail/checkout_sale_lines.dart';
import 'package:billberrylite/domain/services/retail/retail_import_schema.dart';
import 'package:billberrylite/domain/store/common/customer_store.dart';
import 'package:billberrylite/domain/store/retail/attribute_store.dart';
import 'package:billberrylite/domain/store/retail/cart_store.dart';
import 'package:billberrylite/domain/store/retail/product_store.dart';

/// Tax on, in a country the test picks.
class _Business extends BusinessDetailsRepository {
  _Business(this.country);
  final String country;

  @override
  BusinessDetails? get() => BusinessDetails(country: country, taxEnabled: true);
}

void main() {
  group('PriceGstRule', () {
    const rule = PriceGstRule.india2025;

    test('up to and including the limit is the low rate', () {
      expect(rule.rateFor(2400, isTaxInclusive: false), 5);
      expect(rule.rateFor(2500, isTaxInclusive: false), 5);
      expect(rule.rateFor(2500.01, isTaxInclusive: false), 18);
    });

    test('prices including GST compare with the limit plus low-rate tax', () {
      expect(rule.thresholdFor(isTaxInclusive: true), 2625);
      expect(rule.rateFor(2625, isTaxInclusive: true), 5);
      expect(rule.rateFor(2626, isTaxInclusive: true), 18);
    });

    test('unit value is the price per unit after the line discount', () {
      expect(PriceGstRule.unitValue(price: 2700, qty: 2, lineDiscount: 500),
          2450);
      expect(PriceGstRule.unitValue(price: 2800, qty: 1), 2800);
    });

    test('discount needed to reach the low rate', () {
      expect(rule.discountToLowRate(2799, isTaxInclusive: false), 299);
      expect(rule.discountToLowRate(2299, isTaxInclusive: false), isNull);
    });

    test('invalid rule is rejected', () {
      expect(const PriceGstRule(limit: 0, lowRate: 5, highRate: 18).isValid,
          isFalse);
    });
  });

  test('import column reads Yes / No, blank and junk as unset', () {
    expect(parseGstByPrice('Yes'), isTrue);
    expect(parseGstByPrice(' no '), isFalse);
    expect(parseGstByPrice(''), isNull);
    expect(parseGstByPrice('maybe'), isNull);
  });

  group('cart picks the rate from price per unit', () {
    late Directory tempDir;
    late ProductStore products;
    late CartStore cart;
    const now = '2026-01-01T00:00:00.000';

    Future<void> setUpCart(String country) async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      GstService.currentPriceRule = PriceGstRule.india2025;
      tempDir = await Directory.systemTemp.createTemp('price_gst_');
      Hive.init(tempDir.path);
      await HiveInit.registerRetailAdapters();
      await Hive.openBox<ProductModel>(HiveBoxNames.products);
      await Hive.openBox<VarianteModel>(HiveBoxNames.variants);
      await Hive.openBox<RetailBundleModel>(HiveBoxNames.bundles);
      await Hive.openBox<CartItemModel>(HiveBoxNames.cartItems);
      await Hive.openBox<BillingTabModel>(HiveBoxNames.billingTabs);
      await Hive.openBox<StockMovementModel>(
          HiveBoxNames.restaurantStockMovements);
      await Hive.openBox(HiveBoxNames.dayManagementBox);
      await Hive.openBox(HiveBoxNames.appCounters);
      await Hive.openBox<Customer>(HiveBoxNames.customer);
      await Hive.openBox<AttributeModel>(HiveBoxNames.attributes);
      await Hive.openBox<AttributeValueModel>(HiveBoxNames.attributeValues);
      await Hive.openBox<ProductAttributeModel>(
          HiveBoxNames.productAttributes);

      await locator.reset();
      products = ProductStore();
      locator.registerSingleton<ProductStore>(products);
      locator.registerSingleton<BundleRepository>(BundleRepository());
      locator.registerSingleton<VariantRepository>(VariantRepository());
      locator.registerSingleton<AuthService>(AuthService());
      locator.registerSingleton<CustomerStore>(
          CustomerStore(CustomerRepository()));
      locator.registerSingleton<GstService>(GstService());
      locator.registerSingleton<BusinessDetailsRepository>(_Business(country));
      locator.registerSingleton<AttributeStore>(AttributeStore());
      cart = CartStore(CartRepository());
    }

    tearDown(() async {
      await locator.reset();
      await Hive.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    Future<void> add(String id, double price,
        {bool byPrice = true, double? fixedRate, int? pieces}) async {
      await products.addProduct(ProductModel(
          productId: 'p$id', productName: id, category: '',
          hasVariants: false, createdAt: now, updateAt: now,
          gstRate: fixedRate, gstByPrice: byPrice ? true : null,
          piecesPerUnit: pieces, allowOrderWhenOutOfStock: true));
      await products.addVariant(VarianteModel(
          varianteId: id, productId: 'p$id', stockQty: 10,
          sellingPrice: price, createdAt: now, status: 'active'));
      final r = await cart.addItem(products.getProductById('p$id')!,
          (await products.getVariantById(id))!);
      expect(r.success, isTrue);
    }

    double rateOf(String id) =>
        cart.items.firstWhere((i) => i.variantId == id).gstRate!;

    test('a shoe above the limit is 18%, at or below it 5%', () async {
      await setUpCart('India');
      await add('a', 2800);
      await add('b', 2400);
      await add('c', 2500);
      expect(rateOf('a'), 18);
      expect(rateOf('b'), 5);
      expect(rateOf('c'), 5);
    });

    test('a line discount moves the rate both ways', () async {
      await setUpCart('India');
      await add('a', 2800);
      await cart.setLineDiscount(
          variantId: 'a', type: DiscountType.amount, value: 400, reason: 'x');
      expect(rateOf('a'), 5);
      expect(cart.bill.totalGst, closeTo(120, 0.01));

      await cart.setLineDiscount(
          variantId: 'a', type: DiscountType.amount, value: 0, reason: 'x');
      expect(rateOf('a'), 18);
    });

    test('a price override below the limit is 5%', () async {
      await setUpCart('India');
      await add('a', 2799);
      expect(rateOf('a'), 18);
      await cart.overrideLinePrice(
          variantId: 'a', newPrice: 2450, reason: 'match');
      expect(rateOf('a'), 5);
    });

    test('quantity 2 of 2,700 with 500 off is 2,450 a pair: 5%', () async {
      await setUpCart('India');
      await add('a', 2700);
      await cart.setQuantity('a', 2);
      expect(rateOf('a'), 18);
      await cart.setLineDiscount(
          variantId: 'a', type: DiscountType.amount, value: 500, reason: 'x');
      expect(rateOf('a'), 5);
    });

    test('prices including GST: 2,625 is 5%, 2,626 is 18%', () async {
      await setUpCart('India');
      await cart.setTaxMode(true);
      await add('a', 2625);
      await add('b', 2626);
      expect(rateOf('a'), 5);
      expect(rateOf('b'), 18);
    });

    test('a fixed-rate product keeps its own rate', () async {
      await setUpCart('India');
      await add('bag', 3000, byPrice: false, fixedRate: 12);
      expect(rateOf('bag'), 12);
    });

    test('outside India a by-price product keeps its fixed rate', () async {
      await setUpCart('United Arab Emirates');
      await add('a', 2000, fixedRate: 18);
      expect(rateOf('a'), 18);
      expect(cart.isGstByPrice('pa'), isFalse);
    });

    double billRate(String id) =>
        cart.bill.lines.firstWhere((l) => l.item.variantId == id).gstRatePercent;

    Future<void> threeItems() async {
      await add('a', 2800);
      await add('b', 2700);
      await add('socks', 500);
      cart.setDiscount(type: DiscountType.amount, value: 600);
    }

    test('bill discount shared first: A 18%, B 5%, socks 5%', () async {
      await setUpCart('India');
      await threeItems();
      final bill = cart.bill;
      expect(billRate('a'), 18);
      expect(billRate('b'), 5);
      expect(billRate('socks'), 5);
      expect(bill.taxableAmount, closeTo(5400, 0.01));
      expect(bill.totalGst, closeTo(453.6 + 121.5 + 22.5, 0.01));
      final adjusted = bill.priceGstAdjustedLines;
      expect(adjusted.map((l) => l.item.variantId), ['b']);
      expect(adjusted.single.priceGstRateBefore, 18);
      expect(adjusted.single.priceGstUnitValue, closeTo(2430, 0.01));
    });

    test('prices including GST: 6,000 less 600 is still 5,400', () async {
      await setUpCart('India');
      await cart.setTaxMode(true);
      await threeItems();
      final bill = cart.bill;
      expect(bill.grandTotal, closeTo(5400, 0.01));
      // 2,520 and 2,430 are both within 2,625 once the discount is shared.
      expect(billRate('a'), 5);
      expect(billRate('b'), 5);
      expect(bill.priceGstAdjustedLines, hasLength(2));
    });

    test('removing the bill discount puts the rate back', () async {
      await setUpCart('India');
      await threeItems();
      cart.setDiscount(value: 0);
      expect(billRate('b'), 18);
      expect(cart.bill.priceGstAdjustedLines, isEmpty);
    });

    test('loyalty points count as a discount', () async {
      await setUpCart('India');
      await add('a', 2800);
      cart.setLoyaltyRedemption(300);
      expect(billRate('a'), 5);
      expect(cart.bill.taxableAmount, closeTo(2500, 0.01));
    });

    test('a fixed-rate line is untouched by the bill discount', () async {
      await setUpCart('India');
      await add('bag', 3000, byPrice: false, fixedRate: 18);
      cart.setDiscount(type: DiscountType.amount, value: 1000);
      expect(billRate('bag'), 18);
      expect(cart.bill.priceGstAdjustedLines, isEmpty);
    });

    test('a box of 3 pairs at 2,700 is 900 a pair: 5%', () async {
      await setUpCart('India');
      await add('box', 2700, pieces: 3);
      expect(rateOf('box'), 5);
      expect(billRate('box'), 5);
    });

    test('saved sale lines carry the by-price audit', () async {
      await setUpCart('India');
      await threeItems();
      final lines = await CheckoutSaleLines.build('s1', cart.bill);
      final b = lines.firstWhere((l) => l.varianteId == 'b');
      final a = lines.firstWhere((l) => l.varianteId == 'a');
      expect(b.gstRate, 5);
      expect(b.gstByPrice, isTrue);
      expect(b.gstRateBeforeDiscount, 18);
      expect(a.gstByPrice, isTrue);
      expect(a.isGstAdjustedByPrice, isFalse);
    });

    test('an edited rule applies to the next line', () async {
      await setUpCart('India');
      await cart.setPriceRule(
          const PriceGstRule(limit: 1000, lowRate: 5, highRate: 18));
      await add('a', 2000);
      expect(rateOf('a'), 18);
      expect((await GstService().getPriceRule()).limit, 1000);
    });
  });
}
