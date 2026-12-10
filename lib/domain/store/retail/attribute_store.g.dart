// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'attribute_store.dart';

// **************************************************************************
// StoreGenerator
// **************************************************************************

// ignore_for_file: non_constant_identifier_names, unnecessary_brace_in_string_interps, unnecessary_lambdas, prefer_expression_function_bodies, lines_longer_than_80_chars, avoid_as, avoid_annotating_with_dynamic, no_leading_underscores_for_local_identifiers

mixin _$AttributeStore on _AttributeStoreBase, Store {
  Computed<List<AttributeValueModel>>? _$allValuesComputed;

  @override
  List<AttributeValueModel> get allValues =>
      (_$allValuesComputed ??= Computed<List<AttributeValueModel>>(
        () => super.allValues,
        name: '_AttributeStoreBase.allValues',
      )).value;

  late final _$attributesAtom = Atom(
    name: '_AttributeStoreBase.attributes',
    context: context,
  );

  @override
  ObservableList<AttributeModel> get attributes {
    _$attributesAtom.reportRead();
    return super.attributes;
  }

  @override
  set attributes(ObservableList<AttributeModel> value) {
    _$attributesAtom.reportWrite(value, super.attributes, () {
      super.attributes = value;
    });
  }

  late final _$attributeValuesAtom = Atom(
    name: '_AttributeStoreBase.attributeValues',
    context: context,
  );

  @override
  ObservableMap<String, ObservableList<AttributeValueModel>>
  get attributeValues {
    _$attributeValuesAtom.reportRead();
    return super.attributeValues;
  }

  @override
  set attributeValues(
    ObservableMap<String, ObservableList<AttributeValueModel>> value,
  ) {
    _$attributeValuesAtom.reportWrite(value, super.attributeValues, () {
      super.attributeValues = value;
    });
  }

  late final _$isLoadingAtom = Atom(
    name: '_AttributeStoreBase.isLoading',
    context: context,
  );

  @override
  bool get isLoading {
    _$isLoadingAtom.reportRead();
    return super.isLoading;
  }

  @override
  set isLoading(bool value) {
    _$isLoadingAtom.reportWrite(value, super.isLoading, () {
      super.isLoading = value;
    });
  }

  late final _$errorMessageAtom = Atom(
    name: '_AttributeStoreBase.errorMessage',
    context: context,
  );

  @override
  String? get errorMessage {
    _$errorMessageAtom.reportRead();
    return super.errorMessage;
  }

  @override
  set errorMessage(String? value) {
    _$errorMessageAtom.reportWrite(value, super.errorMessage, () {
      super.errorMessage = value;
    });
  }

  late final _$selectedAttributeAtom = Atom(
    name: '_AttributeStoreBase.selectedAttribute',
    context: context,
  );

  @override
  AttributeModel? get selectedAttribute {
    _$selectedAttributeAtom.reportRead();
    return super.selectedAttribute;
  }

  @override
  set selectedAttribute(AttributeModel? value) {
    _$selectedAttributeAtom.reportWrite(value, super.selectedAttribute, () {
      super.selectedAttribute = value;
    });
  }

  late final _$loadAttributesAsyncAction = AsyncAction(
    '_AttributeStoreBase.loadAttributes',
    context: context,
  );

  @override
  Future<void> loadAttributes() {
    return _$loadAttributesAsyncAction.run(() => super.loadAttributes());
  }

  late final _$loadValuesForAttributeAsyncAction = AsyncAction(
    '_AttributeStoreBase.loadValuesForAttribute',
    context: context,
  );

  @override
  Future<void> loadValuesForAttribute(String attributeId) {
    return _$loadValuesForAttributeAsyncAction.run(
      () => super.loadValuesForAttribute(attributeId),
    );
  }

  late final _$addAttributeAsyncAction = AsyncAction(
    '_AttributeStoreBase.addAttribute',
    context: context,
  );

  @override
  Future<bool> addAttribute(String name, {int sortOrder = 0}) {
    return _$addAttributeAsyncAction.run(
      () => super.addAttribute(name, sortOrder: sortOrder),
    );
  }

  late final _$updateAttributeAsyncAction = AsyncAction(
    '_AttributeStoreBase.updateAttribute',
    context: context,
  );

  @override
  Future<bool> updateAttribute(
    String attributeId, {
    String? name,
    int? sortOrder,
    bool? isActive,
  }) {
    return _$updateAttributeAsyncAction.run(
      () => super.updateAttribute(
        attributeId,
        name: name,
        sortOrder: sortOrder,
        isActive: isActive,
      ),
    );
  }

  late final _$deleteAttributeAsyncAction = AsyncAction(
    '_AttributeStoreBase.deleteAttribute',
    context: context,
  );

  @override
  Future<bool> deleteAttribute(String attributeId) {
    return _$deleteAttributeAsyncAction.run(
      () => super.deleteAttribute(attributeId),
    );
  }

  late final _$addValueAsyncAction = AsyncAction(
    '_AttributeStoreBase.addValue',
    context: context,
  );

  @override
  Future<bool> addValue(
    String attributeId,
    String value, {
    String? colorCode,
    int sortOrder = 0,
  }) {
    return _$addValueAsyncAction.run(
      () => super.addValue(
        attributeId,
        value,
        colorCode: colorCode,
        sortOrder: sortOrder,
      ),
    );
  }

  late final _$addMultipleValuesAsyncAction = AsyncAction(
    '_AttributeStoreBase.addMultipleValues',
    context: context,
  );

  @override
  Future<bool> addMultipleValues(
    String attributeId,
    List<String> values, {
    List<String?>? colorCodes,
  }) {
    return _$addMultipleValuesAsyncAction.run(
      () =>
          super.addMultipleValues(attributeId, values, colorCodes: colorCodes),
    );
  }

  late final _$updateValueAsyncAction = AsyncAction(
    '_AttributeStoreBase.updateValue',
    context: context,
  );

  @override
  Future<bool> updateValue(
    String valueId, {
    String? value,
    String? colorCode,
    int? sortOrder,
    bool? isActive,
  }) {
    return _$updateValueAsyncAction.run(
      () => super.updateValue(
        valueId,
        value: value,
        colorCode: colorCode,
        sortOrder: sortOrder,
        isActive: isActive,
      ),
    );
  }

  late final _$deleteValueAsyncAction = AsyncAction(
    '_AttributeStoreBase.deleteValue',
    context: context,
  );

  @override
  Future<bool> deleteValue(String valueId) {
    return _$deleteValueAsyncAction.run(() => super.deleteValue(valueId));
  }

  late final _$getProductAttributesAsyncAction = AsyncAction(
    '_AttributeStoreBase.getProductAttributes',
    context: context,
  );

  @override
  Future<List<ProductAttributeModel>> getProductAttributes(String productId) {
    return _$getProductAttributesAsyncAction.run(
      () => super.getProductAttributes(productId),
    );
  }

  late final _$assignAttributesToProductAsyncAction = AsyncAction(
    '_AttributeStoreBase.assignAttributesToProduct',
    context: context,
  );

  @override
  Future<bool> assignAttributesToProduct(
    String productId,
    List<Map<String, dynamic>> attributeAssignments,
  ) {
    return _$assignAttributesToProductAsyncAction.run(
      () => super.assignAttributesToProduct(productId, attributeAssignments),
    );
  }

  late final _$removeAttributesFromProductAsyncAction = AsyncAction(
    '_AttributeStoreBase.removeAttributesFromProduct',
    context: context,
  );

  @override
  Future<bool> removeAttributesFromProduct(String productId) {
    return _$removeAttributesFromProductAsyncAction.run(
      () => super.removeAttributesFromProduct(productId),
    );
  }

  late final _$ensureBaseAttributesAsyncAction = AsyncAction(
    '_AttributeStoreBase.ensureBaseAttributes',
    context: context,
  );

  @override
  Future<void> ensureBaseAttributes({
    List<String>? names,
    Map<String, List<String>> valueOverrides = const {},
  }) {
    return _$ensureBaseAttributesAsyncAction.run(
      () => super.ensureBaseAttributes(
        names: names,
        valueOverrides: valueOverrides,
      ),
    );
  }

  late final _$_AttributeStoreBaseActionController = ActionController(
    name: '_AttributeStoreBase',
    context: context,
  );

  @override
  void clearError() {
    final _$actionInfo = _$_AttributeStoreBaseActionController.startAction(
      name: '_AttributeStoreBase.clearError',
    );
    try {
      return super.clearError();
    } finally {
      _$_AttributeStoreBaseActionController.endAction(_$actionInfo);
    }
  }

  @override
  void selectAttribute(AttributeModel? attribute) {
    final _$actionInfo = _$_AttributeStoreBaseActionController.startAction(
      name: '_AttributeStoreBase.selectAttribute',
    );
    try {
      return super.selectAttribute(attribute);
    } finally {
      _$_AttributeStoreBaseActionController.endAction(_$actionInfo);
    }
  }

  @override
  String toString() {
    return '''
attributes: ${attributes},
attributeValues: ${attributeValues},
isLoading: ${isLoading},
errorMessage: ${errorMessage},
selectedAttribute: ${selectedAttribute},
allValues: ${allValues}
    ''';
  }
}
