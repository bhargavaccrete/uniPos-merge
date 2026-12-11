import 'package:billberrylite/core/logging/logging.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:mobx/mobx.dart';
import 'package:uuid/uuid.dart';

import '../../../core/config/app_config.dart';
import '../../../core/di/service_locator.dart';
import '../../services/retail/variant_attribute_mapper.dart';

// Retail Models
import '../../../data/models/retail/hive_model/product_model_200.dart';
import '../../../data/models/retail/hive_model/variante_model_201.dart';
import '../../../data/models/retail/hive_model/attribute_model_219.dart';
import '../../../data/models/retail/hive_model/attribute_value_model_220.dart';

// Restaurant Models
import '../../../data/models/restaurant/db/itemmodel_302.dart';
import '../../../data/models/restaurant/db/itemvariantemodel_312.dart';

// Stores
import '../retail/product_store.dart';

// Restaurant Hive Database
import '../../../data/models/restaurant/db/database/hive_db.dart';

part 'add_product_form_store.g.dart';

class AddProductFormStore = _AddProductFormStore with _$AddProductFormStore;

/// A blank numeric field parses to 0, but 0 is not "unknown": the profit
/// report treats a 0 cost as free (100% margin) and low-stock alerts skip a 0
/// min stock instead of using the store threshold. Save blank as null.
double? blankAsNull(double v) => v > 0 ? v : null;

/// Unified form store for adding products/items
/// Adapts fields based on AppConfig.businessMode
abstract class _AddProductFormStore with Store, StoreErrorLog {
  @override
  LogModule get logModule => LogModule.product;

  final _uuid = const Uuid();

  // ==================== COMMON FIELDS ====================

  @observable
  String name = '';

  @observable
  String description = '';

  @observable
  String? imagePath;

  @observable
  Uint8List? imageBytes;

  @observable
  String? selectedCategoryId;

  @observable
  double price = 0.0;

  @observable
  double taxRate = 0.0;

  @observable
  bool isEnabled = true;

  // ==================== RETAIL-SPECIFIC FIELDS ====================

  @observable
  String? brandName;

  @observable
  String? subCategory;

  @observable
  double mrp = 0.0;

  @observable
  double costPrice = 0.0;

  @observable
  String? hsnCode;

  @observable
  String sku = '';

  @observable
  String barcode = '';

  /// RETAIL opening stock. `double` so loose goods can start at 10.5 kg.
  /// (Restaurant keeps its own [restaurantStockQuantity], already a double.)
  @observable
  double stockQuantity = 0;

  @observable
  double minStock = 0;

  /// Selected shared Tax entity. The canonical link — [taxRate] is only a
  /// cached percentage derived from it (see [setSelectedTaxId]).
  @observable
  String? selectedTaxId;

  /// Sells by weight/volume rather than whole pieces. The one switch that lets
  /// a fractional quantity be typed anywhere in the app for these variants;
  /// when on, [unit] names the measure.
  @observable
  bool isDecimalQuantity = false;

  /// Optional expiry for this product's variants. Null = does not expire.
  @observable
  DateTime? expiryDate;

  @observable
  String productType = 'simple'; // 'simple' or 'variable'

  @observable
  ObservableList<String> selectedAttributeIds = ObservableList<String>();

  @observable
  ObservableMap<String, List<String>> selectedAttributeValues = ObservableMap<String, List<String>>();

  @observable
  ObservableList<VariantFormData> retailVariants = ObservableList<VariantFormData>();

  /// Descriptor values for a SIMPLE product, keyed by attribute NAME
  /// (Settings → Simple Product Fields). Variable products carry their
  /// descriptors on each generated variant instead.
  @observable
  ObservableMap<String, String> simpleFieldValues = ObservableMap<String, String>();

  // ==================== RESTAURANT-SPECIFIC FIELDS ====================

  @observable
  String isVeg = 'veg'; // 'veg' or 'non-veg'

  /// Unit of measure. Restaurant always sets it; retail sets it only when
  /// [isDecimalQuantity] is on (otherwise the variant is counted in pieces).
  @observable
  String? unit;

  @observable
  bool trackInventory = false;

  @observable
  double restaurantStockQuantity = 0.0;

  @observable
  bool allowOrderWhenOutOfStock = false;

  @observable
  bool isSoldByWeight = false;

  @observable
  bool hasPortionSizes = false;

  @observable
  ObservableList<PortionSizeFormData> portionSizes = ObservableList<PortionSizeFormData>();

  @observable
  ObservableList<String> selectedChoiceIds = ObservableList<String>();

  @observable
  ObservableList<String> selectedExtraIds = ObservableList<String>();

  @observable
  ObservableMap<String, ExtraConstraint> extraConstraints = ObservableMap<String, ExtraConstraint>();

  // ==================== FORM STATE ====================

  @observable
  bool isLoading = false;

  @observable
  String? errorMessage;

  @observable
  bool isSubmitted = false;

  // ==================== COMPUTED ====================

  @computed
  bool get isRetail => AppConfig.isRetail;

  @computed
  bool get isRestaurant => AppConfig.isRestaurant;

  @computed
  bool get isVariableProduct => productType == 'variable';

  @computed
  bool get isSimpleProduct => productType == 'simple';

  @computed
  bool get hasVariants => isRetail ? retailVariants.isNotEmpty : portionSizes.isNotEmpty;

  @computed
  bool get isValid {
    // Common validation
    if (name.trim().isEmpty) return false;
    if (selectedCategoryId == null) return false;

    if (isRetail) {
      // Retail validation
      if (isSimpleProduct && price <= 0) return false;
      if (isVariableProduct && retailVariants.isEmpty) return false;
      if (isVariableProduct && _unpricedVariantNames.isNotEmpty) return false;
    } else {
      // Restaurant validation
      if (!hasPortionSizes && price <= 0) return false;
      if (hasPortionSizes && portionSizes.isEmpty) return false;
    }

    return true;
  }

  @computed
  String get validationMessage {
    if (name.trim().isEmpty) return 'Product name is required';
    if (selectedCategoryId == null) return 'Please select a category';

    if (isRetail) {
      if (isSimpleProduct && price <= 0) return 'Price must be greater than 0';
      if (isVariableProduct && retailVariants.isEmpty) {
        return 'Please add at least one variant';
      }
      if (isVariableProduct) {
        final unpriced = _unpricedVariantNames;
        if (unpriced.isNotEmpty) {
          return 'Enter a selling price for: ${unpriced.join(', ')}';
        }
      }
    } else {
      if (!hasPortionSizes && price <= 0) return 'Price must be greater than 0';
      if (hasPortionSizes && portionSizes.isEmpty) {
        return 'Please add at least one portion size';
      }
    }

    return '';
  }

  /// Generated rows start at price 0 and a 0 price bills at ₹0 (it does not
  /// fall back to MRP), so every variant must be priced before saving.
  List<String> get _unpricedVariantNames => [
        for (final v in retailVariants)
          if (v.price <= 0) v.name.trim().isEmpty ? 'Variant' : v.name,
      ];

  /// Barcodes typed in this form that are already held by another variant in
  /// the catalogue, or repeated within the form. Checked BEFORE any write: the
  /// repository refuses them too, but only after the product row exists.
  String? barcodeConflict(
    ProductStore productStore,
    Iterable<({String id, String barcode})> rows,
  ) {
    final seen = <String>{};
    for (final row in rows) {
      final code = row.barcode.trim();
      if (code.isEmpty) continue;
      if (productStore.isBarcodeTaken(code, exceptVariantId: row.id) ||
          !seen.add(code)) {
        return 'Barcode "$code" is already used by another variant';
      }
    }
    return null;
  }

  @computed
  double get profitMargin {
    if (costPrice <= 0 || price <= 0) return 0;
    return ((price - costPrice) / costPrice) * 100;
  }

  @computed
  double get profitAmount {
    if (costPrice <= 0 || price <= 0) return 0;
    return price - costPrice;
  }

  // ==================== ACTIONS - COMMON ====================

  @action
  void setName(String value) => name = value;

  @action
  void setDescription(String value) => description = value;

  @action
  void setImagePath(String? value) => imagePath = value;

  @action
  void setImageBytes(Uint8List? value) => imageBytes = value;

  @action
  void setSelectedCategoryId(String? value) => selectedCategoryId = value;

  @action
  void setPrice(double value) => price = value;

  @action
  void setTaxRate(double value) => taxRate = value;

  @action
  void setIsEnabled(bool value) => isEnabled = value;

  // ==================== ACTIONS - RETAIL ====================

  @action
  void setBrandName(String? value) => brandName = value;

  @action
  void setSubCategory(String? value) => subCategory = value;

  @action
  void setMrp(double value) => mrp = value;

  @action
  void setCostPrice(double value) => costPrice = value;

  @action
  void setHsnCode(String? value) => hsnCode = value;

  @action
  void setSku(String value) => sku = value;

  @action
  void setBarcode(String value) => barcode = value;

  @action
  void setStockQuantity(double value) => stockQuantity = value;

  @action
  void setMinStock(double value) => minStock = value;

  @action
  void setProductType(String value) {
    productType = value;
    if (value == 'simple') {
      retailVariants.clear();
      selectedAttributeIds.clear();
      selectedAttributeValues.clear();
    } else {
      // Variable products describe themselves per generated variant.
      simpleFieldValues.clear();
    }
  }

  @action
  void setSimpleFieldValue(String attributeName, String value) {
    final v = value.trim();
    if (v.isEmpty) {
      simpleFieldValues.remove(attributeName);
    } else {
      simpleFieldValues[attributeName] = v;
    }
  }

  @action
  void toggleAttribute(String attributeId) {
    if (selectedAttributeIds.contains(attributeId)) {
      selectedAttributeIds.remove(attributeId);
      selectedAttributeValues.remove(attributeId);
    } else {
      selectedAttributeIds.add(attributeId);
      selectedAttributeValues[attributeId] = [];
    }
  }

  @action
  void toggleAttributeValue(String attributeId, String valueId) {
    if (!selectedAttributeValues.containsKey(attributeId)) {
      selectedAttributeValues[attributeId] = [];
    }

    final values = selectedAttributeValues[attributeId]!;
    if (values.contains(valueId)) {
      values.remove(valueId);
    } else {
      values.add(valueId);
    }
    selectedAttributeValues[attributeId] = values.toList(); // Trigger reactivity
  }

  @action
  void generateRetailVariants(
    List<AttributeModel> attributes,
    List<AttributeValueModel> allValues,
  ) {
    retailVariants.clear();

    // Get selected attribute values
    final selectedAttrs = <String, List<AttributeValueModel>>{};
    for (final attrId in selectedAttributeIds) {
      final valueIds = selectedAttributeValues[attrId] ?? [];
      if (valueIds.isNotEmpty) {
        final attr = attributes.firstWhere((a) => a.attributeId == attrId);
        final values = allValues
            .where((v) => v.attributeId == attrId && valueIds.contains(v.valueId))
            .toList();
        if (values.isNotEmpty) {
          selectedAttrs[attr.name] = values;
        }
      }
    }

    if (selectedAttrs.isEmpty) return;

    // Generate combinations
    final combinations = _generateCombinations(selectedAttrs);

    for (final combo in combinations) {
      final variantName = combo.values.map((v) => v.value).join(' - ');
      retailVariants.add(VariantFormData(
        id: _uuid.v4(),
        name: variantName,
        attributes: Map.fromEntries(
          combo.entries.map((e) => MapEntry(e.key, e.value.value)),
        ),
        // Keyed by attributeId, NOT by name — every reader
        // (AttributeStore.attributesOf, VariantPickerDialog) resolves the key
        // with getAttributeById. A name key silently resolved to null, which
        // dropped these variants to the frozen customAttributes fallback so a
        // renamed attribute value never reached them.
        attributeValueIds: Map.fromEntries(
          combo.entries.map((e) => MapEntry(e.value.attributeId, e.value.valueId)),
        ),
        price: price,
        costPrice: costPrice,
        mrp: mrp,
        stockQuantity: stockQuantity,
      ));
    }
  }

  List<Map<String, AttributeValueModel>> _generateCombinations(
    Map<String, List<AttributeValueModel>> attrs,
  ) {
    if (attrs.isEmpty) return [];

    final keys = attrs.keys.toList();
    final result = <Map<String, AttributeValueModel>>[];

    void generate(int index, Map<String, AttributeValueModel> current) {
      if (index == keys.length) {
        result.add(Map.from(current));
        return;
      }

      final key = keys[index];
      for (final value in attrs[key]!) {
        current[key] = value;
        generate(index + 1, current);
      }
    }

    generate(0, {});
    return result;
  }

  @action
  void addRetailVariant() {
    retailVariants.add(VariantFormData(
      id: _uuid.v4(),
      name: '',
      attributes: {},
      attributeValueIds: {},
      price: price,
      costPrice: costPrice,
      mrp: mrp,
      stockQuantity: 0,
    ));
  }

  @action
  void updateRetailVariant(int index, VariantFormData variant) {
    if (index >= 0 && index < retailVariants.length) {
      retailVariants[index] = variant;
    }
  }

  @action
  void removeRetailVariant(int index) {
    if (index >= 0 && index < retailVariants.length) {
      retailVariants.removeAt(index);
    }
  }

  // ==================== ACTIONS - RESTAURANT ====================

  /// Sets the tax link AND refreshes the cached [taxRate] from it, so the two
  /// can never disagree. Passing null clears both.
  @action
  void setSelectedTaxId(String? value) {
    selectedTaxId = value;
    if (value == null) {
      taxRate = 0;
      return;
    }
    for (final t in taxStore.taxes) {
      if (t.id == value) {
        taxRate = (t.taxperecentage ?? 0).toDouble();
        return;
      }
    }
    taxRate = 0;
  }

  @action
  void setIsDecimalQuantity(bool value) {
    isDecimalQuantity = value;
    // Collapsing back to pieces must not leave a stale 'kg' behind.
    unit = value ? (unit == null || unit == 'piece' ? 'kg' : unit) : 'piece';
  }

  @action
  void setExpiryDate(DateTime? value) => expiryDate = value;

  @action
  void setIsVeg(String value) => isVeg = value;

  @action
  void setUnit(String? value) => unit = value;

  @action
  void setTrackInventory(bool value) => trackInventory = value;

  @action
  void setRestaurantStockQuantity(double value) => restaurantStockQuantity = value;

  @action
  void setAllowOrderWhenOutOfStock(bool value) => allowOrderWhenOutOfStock = value;

  @action
  void setIsSoldByWeight(bool value) => isSoldByWeight = value;

  @action
  void setHasPortionSizes(bool value) {
    hasPortionSizes = value;
    if (!value) {
      portionSizes.clear();
    }
  }

  @action
  void addPortionSize() {
    portionSizes.add(PortionSizeFormData(
      id: _uuid.v4(),
      name: '',
      price: 0.0,
      stockQuantity: 0.0,
      trackInventory: trackInventory,
    ));
  }

  @action
  void updatePortionSize(int index, PortionSizeFormData size) {
    if (index >= 0 && index < portionSizes.length) {
      portionSizes[index] = size;
    }
  }

  @action
  void removePortionSize(int index) {
    if (index >= 0 && index < portionSizes.length) {
      portionSizes.removeAt(index);
    }
  }

  @action
  void toggleChoiceGroup(String choiceId) {
    if (selectedChoiceIds.contains(choiceId)) {
      selectedChoiceIds.remove(choiceId);
    } else {
      selectedChoiceIds.add(choiceId);
    }
  }

  @action
  void toggleExtraGroup(String extraId) {
    if (selectedExtraIds.contains(extraId)) {
      selectedExtraIds.remove(extraId);
      extraConstraints.remove(extraId);
    } else {
      selectedExtraIds.add(extraId);
      extraConstraints[extraId] = ExtraConstraint(min: 0, max: 5);
    }
  }

  @action
  void setExtraConstraint(String extraId, int min, int max) {
    extraConstraints[extraId] = ExtraConstraint(min: min, max: max);
  }

  // ==================== FORM SUBMISSION ====================

  @action
  Future<bool> submit() async {
    if (!isValid) {
      errorMessage = validationMessage;
      return false;
    }

    isLoading = true;
    errorMessage = null;

    try {
      if (isRetail) {
        await _submitRetailProduct();
      } else {
        if (!await _submitRestaurantItem()) {
          // addItem refused (plan item cap, duplicate name/code, etc.) without
          // throwing — report it as a failure so the UI doesn't claim success.
          errorMessage = itemStore.errorMessage ?? 'Could not save item.';
          return false;
        }
      }

      isSubmitted = true;
      return true;
    } catch (e, s) {
      errorMessage = e is StateError
          ? e.message
          : logFailure('PRODUCT_SAVE_FAILED', 'Failed to save', e, s);
      return false;
    } finally {
      isLoading = false;
    }
  }

  /// Resolves the display name of [selectedCategoryId], used as the SKU
  /// prefix. Returns null if no category is selected/found (the generator
  /// falls back to a generic prefix in that case).
  String? get _selectedCategoryName {
    for (final c in categoryStore.categories) {
      if (c.id == selectedCategoryId) return c.name;
    }
    return null;
  }

  /// Auto-generates a SKU only when [currentSku] is blank — an existing SKU
  /// (user-typed or previously generated) is never touched.
  Future<String> _skuOrGenerated(String currentSku) async {
    if (currentSku.trim().isNotEmpty) return currentSku;
    return skuGeneratorService.generate(_selectedCategoryName);
  }

  Future<void> _submitRetailProduct() async {
    final productStore = locator<ProductStore>();

    // Plan gate — a capped plan must not be seeded past its product limit
    // during onboarding either. Same guard the POS add-product screen uses.
    if (!productStore.canAddProduct) {
      final max = productStore.productLimit;
      throw StateError(
        'Product limit reached${max != null ? ' (max $max)' : ''}. '
        'Upgrade your plan to add more.',
      );
    }

    // New rows have no saved id yet, so nothing is excluded from the check.
    final conflict = barcodeConflict(
      productStore,
      isVariableProduct
          ? [for (final v in retailVariants) (id: '', barcode: v.barcode)]
          : [(id: '', barcode: barcode)],
    );
    if (conflict != null) throw StateError(conflict);

    final productId = _uuid.v4();

    // Create product
    final product = ProductModel.fromProduct(
      productId: productId,
      productName: name.trim(),
      category: selectedCategoryId!,
      subCategory: subCategory,
      brandName: brandName,
      imagePath: imagePath,
      imageBytes: imageBytes,
      description: description.isNotEmpty ? description : null,
      hasVariants: isVariableProduct,
      productType: productType,
      defaultPrice: isSimpleProduct ? price : null,
      defaultMrp: isSimpleProduct ? blankAsNull(mrp) : null,
      defaultCostPrice: isSimpleProduct ? blankAsNull(costPrice) : null,
      gstRate: taxRate > 0 ? taxRate : null,
      taxId: selectedTaxId,
      hsnCode: hsnCode,
      allowOrderWhenOutOfStock: allowOrderWhenOutOfStock,
    );

    await productStore.addProduct(product);

    try {
      await _addRetailVariants(productStore, productId);
    } catch (_) {
      // Undo the product row (cascades any variants already written), so a
      // refused save leaves nothing half-saved and a retry starts clean.
      await productStore.deleteProduct(productId);
      rethrow;
    }
  }

  Future<void> _addRetailVariants(
    ProductStore productStore,
    String productId,
  ) async {
    // Create variants — every variant gets its own SKU (auto-generated only
    // when left blank; each call advances the shared global sequence).
    if (isVariableProduct) {
      for (final variantData in retailVariants) {
        final variant = VarianteModel.create(
          varianteId: variantData.id,
          productId: productId,
          sku: await _skuOrGenerated(variantData.sku),
          barcode: variantData.barcode,
          customAttributes: mergeVariantAttributes(variantData.attributes),
          attributeValueIds: variantData.attributeValueIds,
          mrp: blankAsNull(variantData.mrp),
          costPrice: blankAsNull(variantData.costPrice),
          sellingPrice: variantData.price,
          stockQty: variantData.stockQuantity,
          minStock: blankAsNull(minStock),
          taxRate: taxRate > 0 ? taxRate : null,
          taxId: selectedTaxId,
          isDecimalQuantity: isDecimalQuantity,
          unit: unit,
          expiryDate: expiryDate?.toIso8601String(),
        );
        // A refused variant must not pass silently: the caller rolls the
        // product back and `submit()` reports it via errorMessage.
        final result = await productStore.addVariant(variant);
        if (!result.success) {
          throw StateError(result.errorMessage ?? 'Could not save variant.');
        }
      }
    } else {
      // Create default variant for simple product
      final variant = VarianteModel.create(
        varianteId: _uuid.v4(),
        productId: productId,
        sku: await _skuOrGenerated(sku),
        barcode: barcode,
        mrp: blankAsNull(mrp),
        costPrice: blankAsNull(costPrice),
        sellingPrice: price,
        stockQty: stockQuantity,
        minStock: blankAsNull(minStock),
        isDefault: true,
        taxRate: taxRate > 0 ? taxRate : null,
        taxId: selectedTaxId,
        isDecimalQuantity: isDecimalQuantity,
        unit: unit,
        expiryDate: expiryDate?.toIso8601String(),
        customAttributes: mergeVariantAttributes(Map.of(simpleFieldValues)),
      );
      final result = await productStore.addVariant(variant);
      if (!result.success) {
        throw StateError(result.errorMessage ?? 'Could not save variant.');
      }
    }
  }

  Future<bool> _submitRestaurantItem() async {
    final itemId = _uuid.v4();

    // Create item variants if has portion sizes
    List<ItemVariante>? variants;
    if (hasPortionSizes && portionSizes.isNotEmpty) {
      variants = portionSizes.map((ps) => ItemVariante(
        variantId: ps.id,
        price: ps.price,
        trackInventory: ps.trackInventory,
        stockQuantity: ps.stockQuantity,
      )).toList();
    }

    // Create extra constraints map
    Map<String, Map<String, int>>? constraintsMap;
    if (extraConstraints.isNotEmpty) {
      constraintsMap = {};
      for (final entry in extraConstraints.entries) {
        constraintsMap[entry.key] = {
          'min': entry.value.min,
          'max': entry.value.max,
        };
      }
    }

    // Use stored bytes or convert imagePath to imageBytes if available
    Uint8List? finalImageBytes = imageBytes;

    if (finalImageBytes == null && imagePath != null && imagePath!.isNotEmpty) {
      try {
        final file = File(imagePath!);
        if (file.existsSync()) {
          finalImageBytes = await file.readAsBytes();
        }
      } catch (e, s) {
        AppLogger.warning(
          module: LogModule.product,
          event: 'PRODUCT_IMAGE_READ_FAILED',
          title: 'Product image could not be read; saved without it',
          error: e,
          stack: s,
        );
      }
    }

    final item = Items(
      id: itemId,
      name: name.trim(),
      price: hasPortionSizes ? null : price,
      description: description.isNotEmpty ? description : null,
      imageBytes: finalImageBytes,
      categoryOfItem: selectedCategoryId,
      isVeg: isVeg,
      unit: unit,
      variant: variants,
      choiceIds: selectedChoiceIds.isNotEmpty ? selectedChoiceIds.toList() : null,
      extraId: selectedExtraIds.isNotEmpty ? selectedExtraIds.toList() : null,
      extraConstraints: constraintsMap,
      trackInventory: trackInventory,
      stockQuantity: restaurantStockQuantity,
      allowOrderWhenOutOfStock: allowOrderWhenOutOfStock,
      isSoldByWeight: isSoldByWeight,
      taxRate: taxRate > 0 ? taxRate : null,
      isEnabled: isEnabled,
      createdTime: DateTime.now(),
    );

    // Propagate the store result so a plan-cap / duplicate rejection surfaces as
    // a real failure instead of a false "added successfully".
    return await itemStore.addItem(item);
  }

  // ==================== RESET ====================

  @action
  void reset() {
    // Common
    name = '';
    description = '';
    imagePath = null;
    imageBytes = null;
    selectedCategoryId = null;
    price = 0.0;
    taxRate = 0.0;
    isEnabled = true;

    // Retail
    brandName = null;
    subCategory = null;
    mrp = 0.0;
    costPrice = 0.0;
    hsnCode = null;
    sku = '';
    barcode = '';
    stockQuantity = 0;
    minStock = 0;
    selectedTaxId = null;
    isDecimalQuantity = false;
    expiryDate = null;
    productType = 'simple';
    selectedAttributeIds.clear();
    selectedAttributeValues.clear();
    retailVariants.clear();

    // Restaurant
    isVeg = 'veg';
    unit = null;
    trackInventory = false;
    restaurantStockQuantity = 0.0;
    allowOrderWhenOutOfStock = false;
    isSoldByWeight = false;
    hasPortionSizes = false;
    portionSizes.clear();
    selectedChoiceIds.clear();
    selectedExtraIds.clear();
    extraConstraints.clear();

    // Form state
    isLoading = false;
    errorMessage = null;
    isSubmitted = false;
  }
}

// ==================== HELPER CLASSES ====================

class VariantFormData {
  final String id;
  String name;
  Map<String, String> attributes;
  Map<String, String> attributeValueIds;
  String sku;
  String barcode;
  double price;
  double costPrice;
  double mrp;
  double stockQuantity;

  VariantFormData({
    required this.id,
    required this.name,
    required this.attributes,
    required this.attributeValueIds,
    this.sku = '',
    this.barcode = '',
    this.price = 0.0,
    this.costPrice = 0.0,
    this.mrp = 0.0,
    this.stockQuantity = 0,
  });

  VariantFormData copyWith({
    String? name,
    Map<String, String>? attributes,
    Map<String, String>? attributeValueIds,
    String? sku,
    String? barcode,
    double? price,
    double? costPrice,
    double? mrp,
    double? stockQuantity,
  }) {
    return VariantFormData(
      id: id,
      name: name ?? this.name,
      attributes: attributes ?? this.attributes,
      attributeValueIds: attributeValueIds ?? this.attributeValueIds,
      sku: sku ?? this.sku,
      barcode: barcode ?? this.barcode,
      price: price ?? this.price,
      costPrice: costPrice ?? this.costPrice,
      mrp: mrp ?? this.mrp,
      stockQuantity: stockQuantity ?? this.stockQuantity,
    );
  }
}

class PortionSizeFormData {
  final String id;
  String name;
  double price;
  double stockQuantity;
  bool trackInventory;

  PortionSizeFormData({
    required this.id,
    required this.name,
    required this.price,
    this.stockQuantity = 0.0,
    this.trackInventory = false,
  });

  PortionSizeFormData copyWith({
    String? name,
    double? price,
    double? stockQuantity,
    bool? trackInventory,
  }) {
    return PortionSizeFormData(
      id: id,
      name: name ?? this.name,
      price: price ?? this.price,
      stockQuantity: stockQuantity ?? this.stockQuantity,
      trackInventory: trackInventory ?? this.trackInventory,
    );
  }
}

class ExtraConstraint {
  final int min;
  final int max;

  ExtraConstraint({required this.min, required this.max});
}