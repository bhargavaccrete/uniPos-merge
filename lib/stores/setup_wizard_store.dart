import 'package:billberrylite/core/logging/logging.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobx/mobx.dart';
import 'package:billberrylite/data/models/common/business_type.dart';
import 'package:billberrylite/data/models/common/business_details.dart';
import 'package:billberrylite/models/tax_details.dart';
import 'package:billberrylite/data/repositories/business_type_repository.dart';
import 'package:billberrylite/data/repositories/business_details_repository.dart';
import 'package:billberrylite/data/repositories/tax_details_repository.dart';
import 'package:billberrylite/core/config/app_config.dart';
import 'package:billberrylite/core/constants/retail_store_types.dart';
import 'package:billberrylite/core/constants/restaurant_store_types.dart';
import 'package:billberrylite/core/init/hive_init.dart';
import 'package:billberrylite/core/init/mode_services.dart';
import 'package:billberrylite/core/di/service_locator.dart' as sl;
import 'package:billberrylite/domain/services/retail/store_settings_service.dart';
import 'package:billberrylite/domain/services/retail/store_type_attribute_defaults_service.dart';
import 'package:billberrylite/domain/services/common/device_id_service.dart';
import 'package:billberrylite/domain/services/common/license_api_service.dart';

part 'setup_wizard_store.g.dart';

class SetupWizardStore = _SetupWizardStore with _$SetupWizardStore;

abstract class _SetupWizardStore with Store {
  final BusinessTypeRepository _businessTypeRepo;
  final BusinessDetailsRepository _businessDetailsRepo;
  final TaxDetailsRepository _taxDetailsRepo;

  _SetupWizardStore({
    required BusinessTypeRepository businessTypeRepo,
    required BusinessDetailsRepository businessDetailsRepo,
    required TaxDetailsRepository taxDetailsRepo,
  })  : _businessTypeRepo = businessTypeRepo,
        _businessDetailsRepo = businessDetailsRepo,
        _taxDetailsRepo = taxDetailsRepo;

  // ==================== OBSERVABLE STATE ====================

  @observable
  int currentStep = 0;

  @observable
  bool isLoading = false;

  @observable
  String? errorMessage;

  // Business Type
  @observable
  String? selectedBusinessTypeId;

  @observable
  String? selectedBusinessTypeName;

  /// Retail sub-type: a stable `RetailStoreTypes` key (e.g. 'garment').
  /// Meaningless for restaurant, so it is cleared whenever the business type
  /// moves away from retail.
  @observable
  String? selectedRetailStoreType;

  /// Restaurant sub-type: a stable `RestaurantStoreTypes` key (e.g. 'cafe').
  /// Meaningless for retail, so it is cleared whenever the business type moves
  /// away from restaurant. Mirrors [selectedRetailStoreType].
  @observable
  String? selectedRestaurantStoreType;

  // Store Details
  @observable
  String storeName = '';

  @observable
  String ownerName = '';

  @observable
  String phone = '';

  @observable
  String email = '';

  @observable
  String address = '';

  @observable
  String gstin = '';

  @observable
  String pan = '';

  /// Food-business licence number (FSSAI in India). Optional everywhere —
  /// `FoodLicenseRule` owns the country-specific label and validation.
  @observable
  String foodLicenseNo = '';

  @observable
  String city = '';

  @observable
  String state = '';

  @observable
  String country = '';

  @observable
  String pincode = '';

  @observable
  bool isSetupComplete = false;


  /*-----------------  TAX DETAILS ---------------*///

  // Restaurant path's tax-inclusive/exclusive toggle (retail uses `taxInclusive`
  // for the same concept). Renamed from the old `taxEnabled` to free that name up
  // for the unrelated "does this business use tax features" flag below.
  @observable
  bool taxInclusiveRestaurant = true;

  @observable
  bool taxInclusive = true;

  // Two distinct concepts, kept as separate fields even though V1 onboarding always
  // sets them identically (see _onTaxRegistrationStatusChanged in
  // storeDetailsScreen.dart — the wizard exposes exactly one Yes/No question, no
  // separate control for either field): `isRegisteredForTax` is legal/business
  // status, `taxEnabled` is what billing and step-gating logic should actually
  // read. Keeping them apart now means a future "Tax Settings" screen can let an
  // advanced user decouple them (e.g. registered but tax intentionally off)
  // without a schema change — not a V1 feature, just future-proofing the model.
  @observable
  bool isRegisteredForTax = true;

  @observable
  bool taxEnabled = true;

  @observable
  double taxRate = 0.0;

  @observable
  String taxName = 'GST';

  @observable
  String? taxPlaceOfSupply;

  @observable
  bool taxApplyOnDelivery = false;

  @observable
  String? taxNotes;

  @observable
  List<dynamic>? taxRates; // List to store TaxItem objects from UI

  @observable
  Uint8List? logoByte;


  // ==================== COMPUTED ====================

  @computed
  bool get hasBusinessType => selectedBusinessTypeId != null;

  @computed
  bool get hasStoreDetails => storeName.isNotEmpty && ownerName.isNotEmpty && phone.isNotEmpty;

  /// Retail must also say WHICH kind of retail store — asked on **Store
  /// Details**, not here, so it sits with the rest of the store's identity and
  /// with the save that already persists it.
  @computed
  bool get needsRetailStoreType => selectedBusinessTypeId == 'retail';

  @computed
  bool get hasRetailStoreType =>
      RetailStoreTypes.isKnown(selectedRetailStoreType);

  /// Restaurant also says WHICH kind of restaurant — same place/flow as retail.
  @computed
  bool get needsRestaurantStoreType => selectedBusinessTypeId == 'restaurant';

  @computed
  bool get hasRestaurantStoreType =>
      RestaurantStoreTypes.isKnown(selectedRestaurantStoreType);

  @computed
  bool get canProceedFromBusinessType => hasBusinessType;

  @computed
  bool get canProceedFromStoreDetails =>
      hasStoreDetails &&
      (!needsRetailStoreType || hasRetailStoreType) &&
      (!needsRestaurantStoreType || hasRestaurantStoreType);

  @computed
  double get progressPercentage => (currentStep + 1) / 10;

  /// Check if business type selection is locked (after setup completion)
  /// Once locked, user cannot change the business type
  @computed
  bool get isBusinessTypeLocked => AppConfig.isBusinessModeSet;

  // Default business types list. Retail is hidden while AppConfig.retailEnabled
  // is false (restaurant-only release) — flip that flag to bring it back.
  @computed
  List<Map<String, String>> get businessTypes => [
        {'id': 'restaurant', 'name': 'Restaurant', 'description': 'Food service and dining', 'icon': 'restaurant'},
        if (AppConfig.retailEnabled)
          {'id': 'retail', 'name': 'Retail Store', 'description': 'General retail and shopping', 'icon': 'store'},
      ];

  // ==================== ACTIONS ====================

  @action
  void setCurrentStep(int step) {
    currentStep = step;
  }

  /// Prefer [setCurrentStep] from the wizard screen, which knows the real step
  /// count. The step list is DYNAMIC (business type, tax registration, and the
  /// settings/users entitlements all add or remove steps), so a hardcoded
  /// ceiling here would disagree with the rendered PageView the moment the list
  /// changes — leaving Continue doing nothing.
  @action
  void nextStep({int? maxStep}) {
    if (maxStep == null || currentStep < maxStep) {
      currentStep++;
    }
  }

  @action
  void previousStep() {
    if (currentStep > 0) {
      currentStep--;
    }
  }

  /// Pick the retail store type. Silently ignores an unknown key so a stale
  /// caller can never park the wizard on a value `canProceedFromBusinessType`
  /// will refuse.
  @action
  void selectRetailStoreType(String key) {
    if (!RetailStoreTypes.isKnown(key)) return;
    selectedRetailStoreType = key;
  }

  /// Pick the restaurant store type. Mirrors [selectRetailStoreType].
  @action
  void selectRestaurantStoreType(String key) {
    if (!RestaurantStoreTypes.isKnown(key)) return;
    selectedRestaurantStoreType = key;
  }

  @action
  Future<void> selectBusinessType(String id, String name) async {
    selectedBusinessTypeId = id;
    selectedBusinessTypeName = name;

    // A restaurant has no retail store type (and vice versa). Drop any stale
    // pick so it can't be persisted onto the wrong business.
    if (id != 'retail') {
      selectedRetailStoreType = null;
    }
    if (id != 'restaurant') {
      selectedRestaurantStoreType = null;
    }

    // Determine the business mode based on selection
    final mode = id == 'restaurant'
        ? BusinessMode.restaurant
        : BusinessMode.retail;

    // ignore: avoid_print

    // During setup wizard (before setup is complete), use forceSetBusinessMode
    // to allow user to change their mind. The mode is only permanently locked
    // when completeSetup() is called.
    if (!AppConfig.isSetupComplete) {
      try {
        // Use forceSetBusinessMode during setup to allow changing selection
        await AppConfig.forceSetBusinessMode(mode);
      } catch (e, s) {
        AppLogger.warning(
          module: LogModule.settings,
          event: 'BUSINESS_MODE_SAVE_FAILED',
          title: 'Business mode could not be saved during setup',
          error: e,
          stack: s,
        );
      }
    }

    // Always ensure Hive boxes and GetIt dependencies are initialized
    // This handles both first-time setup and cases where user goes back/forward
    try {
      // ignore: avoid_print
      // Initialize Hive boxes for the selected business mode
      // This is needed because the Add Product screen will access these boxes
      await HiveInit.initializeForMode(mode);
      // ignore: avoid_print

      // ignore: avoid_print
      // Register GetIt dependencies for the selected business mode
      // This must be done after Hive boxes are opened
      await _registerBusinessDependencies(mode);
      // ignore: avoid_print
    } catch (e, stack) {
      // Never swallow this silently: a failure here used to surface much later
      // as a confusing "not registered inside GetIt" crash on a wizard step.
      // Flow is unchanged (this runs on back/forward too) — only now it's visible.
      AppLogger.warning(
        module: LogModule.settings,
        event: 'SETUP_WIZARD_BOX_INIT_FAILED',
        title: 'Setup wizard box/dependency init failed',
        error: e,
        stack: stack,
      );
      debugPrint('$stack');
    }
  }

  /// Register GetIt dependencies for the selected business mode
  Future<void> _registerBusinessDependencies(BusinessMode mode) async {
    await sl.registerBusinessDependencies(mode);
  }

  @action
  void setStoreName(String value) {
    storeName = value;
  }

  @action
  void setOwnerName(String value) {
    ownerName = value;
  }



  @action
  void setLogo(Uint8List? bytes){
    logoByte = bytes;
  }


  // Inside setup_wizard_store.dart

  @action
  void deleteLogo() {
    logoByte = null;
  }

  @action
  void setPhone(String value) {
    phone = value;
  }

  @action
  void setEmail(String value) {
    email = value;
  }

  @action
  void setAddress(String value) {
    address = value;
  }

  @action
  void setGstin(String value) {
    gstin = value;
  }

  @action
  void setPan(String value) {
    pan = value;
  }

  @action
  void setFoodLicenseNo(String value) {
    foodLicenseNo = value;
  }

  @action
  void setCity(String value) {
    city = value;
  }

  @action
  void setState(String value) {
    state = value;
  }

  @action
  void setCountry(String value) {
    country = value;
  }

  @action
  void setPincode(String value) {
    pincode = value;
  }

  @action
  void clearError() {
    errorMessage = null;
  }

  // Tax Actions
  @action
  void setTaxInclusiveRestaurant(bool value) {
    taxInclusiveRestaurant = value;
  }

  @action
  void setTaxInclusive(bool value) {
    taxInclusive = value;
  }

  @action
  void setIsRegisteredForTax(bool value) {
    isRegisteredForTax = value;
  }

  @action
  void setTaxEnabled(bool value) {
    taxEnabled = value;
  }

  @action
  void setTaxRate(double value) {
    taxRate = value;
  }

  @action
  void setTaxName(String value) {
    taxName = value;
  }

  @action
  void setTaxPlaceOfSupply(String? value) {
    taxPlaceOfSupply = value;
  }

  @action
  void setTaxApplyOnDelivery(bool value) {
    taxApplyOnDelivery = value;
  }

  @action
  void setTaxNotes(String? value) {
    taxNotes = value;
  }

  @action
  void setTaxRates(List<dynamic> rates) {
    taxRates = rates;
  }

  // ==================== ASYNC ACTIONS ====================

  @action
  Future<void> loadExistingData() async {
    isLoading = true;
    try {
      // Check AppConfig first for locked business mode
      if (AppConfig.isBusinessModeSet) {
        // Business mode is locked - load from AppConfig
        if (AppConfig.isRestaurant) {
          selectedBusinessTypeId = 'restaurant';
          selectedBusinessTypeName = 'Restaurant';
        } else if (AppConfig.isRetail) {
          selectedBusinessTypeId = 'retail';
          selectedBusinessTypeName = 'Retail Store';
        }
        isSetupComplete = AppConfig.isSetupComplete;
      } else {
        // Load business type from Hive if exists (during setup, before completion)
        final savedType = _businessTypeRepo.getSelectedType();
        if (savedType != null) {
          selectedBusinessTypeId = savedType.id;
          selectedBusinessTypeName = savedType.name;

          // Initialize boxes and dependencies for the saved type
          // This is crucial when restoring a setup session
          final mode = savedType.id == 'restaurant'
              ? BusinessMode.restaurant
              : BusinessMode.retail;

          await HiveInit.initializeForMode(mode);
          await _registerBusinessDependencies(mode);
        } else if (!AppConfig.retailEnabled) {
          // Retail is hidden, so Restaurant is the only option. Auto-select it
          // (sets mode + initializes Hive boxes + registers deps) so the wizard
          // can skip the now-redundant Business Type step.
          await selectBusinessType('restaurant', 'Restaurant');
        }
      }

      // Load business details if exists
      final savedDetails = _businessDetailsRepo.get();
      if (savedDetails != null) {
        storeName = savedDetails.storeName ?? '';
        ownerName = savedDetails.ownerName ?? '';
        phone = savedDetails.phone ?? '';
        email = savedDetails.email ?? '';
        address = savedDetails.address ?? '';
        gstin = savedDetails.gstin ?? '';
        pan = savedDetails.pan ?? '';
        foodLicenseNo = savedDetails.foodLicenseNo ?? '';
        city = savedDetails.city ?? '';
        state = savedDetails.state ?? '';
        country = savedDetails.country ?? '';
        pincode = savedDetails.pincode ?? '';
        logoByte = savedDetails.logo;
        isRegisteredForTax = savedDetails.isRegisteredForTax;
        taxEnabled = savedDetails.taxEnabled;
        // Only restore a key this build still offers, so a retired store type
        // doesn't leave Continue permanently disabled with nothing highlighted.
        if (RetailStoreTypes.isKnown(savedDetails.retailStoreType)) {
          selectedRetailStoreType = savedDetails.retailStoreType;
        }
        if (RestaurantStoreTypes.isKnown(savedDetails.restaurantStoreType)) {
          selectedRestaurantStoreType = savedDetails.restaurantStoreType;
        }
        // Use AppConfig as source of truth for setup complete status
        if (!AppConfig.isBusinessModeSet) {
          isSetupComplete = savedDetails.isSetupComplete;
        }
      }

      // Load tax details if exists
      final savedTax = _taxDetailsRepo.get();
      if (savedTax != null) {
        taxInclusiveRestaurant = savedTax.isInclusive;
        taxInclusive = savedTax.isInclusive;
        taxRate = savedTax.defaultRate;
        taxName = savedTax.taxName;
        taxPlaceOfSupply = savedTax.placeOfSupply;
        taxApplyOnDelivery = savedTax.applyOnDelivery;
        taxNotes = savedTax.notes;
      }
    } catch (e) {
      errorMessage = 'Failed to load data: $e';
    } finally {
      isLoading = false;
    }
  }

  @action
  Future<bool> saveBusinessType() async {
    if (selectedBusinessTypeId == null || selectedBusinessTypeName == null) {
      return true;
    }

    isLoading = true;
    try {
      final businessType = BusinessType(
        id: selectedBusinessTypeId,
        name: selectedBusinessTypeName,
        description: _getDescriptionForType(selectedBusinessTypeId!),
        iconName: _getIconForType(selectedBusinessTypeId!),
        isSelected: true,
      );
      await _businessTypeRepo.saveSelectedType(businessType);

      // Mirror the retail store type onto BusinessDetails right away, so going
      // back and changing it after the Store Details step is already saved
      // doesn't leave the old value on the record until the wizard completes.
      // Only UPDATES an existing record — it must not create one early, since
      // splashScreen resumes the wizard off BusinessDetails.storeName.
      final existingDetails = _businessDetailsRepo.get();
      if (existingDetails != null) {
        await _businessDetailsRepo.save(
          existingDetails.copyWith(
            retailStoreType: selectedRetailStoreType,
            clearRetailStoreType: selectedRetailStoreType == null,
            restaurantStoreType: selectedRestaurantStoreType,
            clearRestaurantStoreType: selectedRestaurantStoreType == null,
          ),
        );
      }
      return true;
    } catch (e) {
      errorMessage = 'Failed to save business type: $e';
      return false;
    } finally {
      isLoading = false;
    }
  }

  @action
  Future<bool> saveBusinessDetails() async {
    isLoading = true;
    try {
      final details = BusinessDetails(
        businessTypeId: selectedBusinessTypeId,
        businessTypeName: selectedBusinessTypeName,
        storeName: storeName,
        ownerName: ownerName,
        phone: phone,
        email: email,
        address: address,
        gstin: gstin,
        pan: pan,
        foodLicenseNo: foodLicenseNo,
        city: city,
        state: state,
        country: country,
        pincode: pincode,
        isRegisteredForTax: isRegisteredForTax,
        taxEnabled: taxEnabled,
        isSetupComplete: false,
        logo: logoByte,
        retailStoreType: selectedRetailStoreType,
        restaurantStoreType: selectedRestaurantStoreType,
      );
      await _businessDetailsRepo.save(details);
      await _seedStoreTypeAttributeDefaults();

      // Also save to StoreSettingsService for use in receipts
      final storeSettings = StoreSettingsService();
      await storeSettings.saveAllSettings(
        storeName: storeName,
        ownerName: ownerName,
        address: address,
        city: city,
        state: state,
        pincode: pincode,
        phone: phone,
        email: email,
        gstNumber: gstin,
      );
      return true;
    } catch (e) {
      errorMessage = 'Failed to save business details: $e';
      return false;
    } finally {
      isLoading = false;
    }
  }

  /// Create the chosen store type's default product attributes, silently.
  ///
  /// Runs the moment the store type is persisted, so the merchant finds the
  /// defaults already waiting in Settings → Product Attributes. It adds NO step,
  /// dialog or prompt to the wizard — this is the only action the selection
  /// performs beyond saving the type itself.
  ///
  /// Safe here: `selectBusinessType('retail')` has already run
  /// `HiveInit.initializeForMode` and `registerBusinessDependencies`, so the
  /// attribute boxes are open and `attributeStore` is registered. Failure is
  /// non-fatal and self-healing — the attributes screen and every product form
  /// call the same idempotent seed on open.
  Future<void> _seedStoreTypeAttributeDefaults() async {
    if (selectedBusinessTypeId != 'retail') return;
    try {
      await StoreTypeAttributeDefaultsService().ensureStoreTypeDefaults();
    } catch (e, logStack) {
      AppLogger.warning(
        module: LogModule.settings,
        event: 'SETUP_WIZARD_ATTRIBUTE_DEFAULTS_FAILED',
        title: 'Setup wizard store-type attribute defaults not seeded',
        error: e,
        stack: logStack,
      );
    }
  }

  @action
  Future<bool> saveTaxDetails() async {
    isLoading = true;
    try {
      // Named tax rates themselves live in the shared TaxStore (see
      // taxSetupStep.dart's _saveTaxesToDatabase) — this record only keeps
      // the wizard step's own UI state so it can be restored on revisit.
      final details = TaxDetails(
        isEnabled: taxEnabled,
        isInclusive: AppConfig.isRestaurant ? taxInclusiveRestaurant : taxInclusive,
        defaultRate: taxRate,
        taxName: taxName,
        placeOfSupply: taxPlaceOfSupply,
        applyOnDelivery: taxApplyOnDelivery,
        notes: taxNotes,
      );
      await _taxDetailsRepo.save(details);
      return true;
    } catch (e) {
      errorMessage = 'Failed to save tax details: $e';
      return false;
    } finally {
      isLoading = false;
    }
  }

  @action
  Future<void> completeSetup() async {
    isLoading = true;
    try {
      // 1. Determine business mode
      final mode = selectedBusinessTypeId == 'restaurant'
          ? BusinessMode.restaurant
          : BusinessMode.retail;

      // 2. Lock business mode in AppConfig (ONE TIME - cannot change later)
      // Only set if not already set (prevents errors on re-running setup)
      if (!AppConfig.isBusinessModeSet) {
        await AppConfig.setBusinessMode(mode);
      }

      // 3. Ensure business dependencies are registered
      // This is critical - must happen before navigating to POS screen
      await _registerBusinessDependencies(mode);

      // 4–5. Both swallow their own errors, so check the result — otherwise
      // setup is marked complete with a missing record.
      if (!await saveBusinessType()) throw StateError(errorMessage!);
      if (!await saveTaxDetails()) throw StateError(errorMessage!);

      // 6. Save business details with setup complete flag
      final details = BusinessDetails(
        businessTypeId: selectedBusinessTypeId,
        businessTypeName: selectedBusinessTypeName,
        storeName: storeName,
        ownerName: ownerName,
        phone: phone,
        email: email,
        address: address,
        gstin: gstin,
        pan: pan,
        foodLicenseNo: foodLicenseNo,
        city: city,
        state: state,
        country: country,
        pincode: pincode,
        isRegisteredForTax: isRegisteredForTax,
        taxEnabled: taxEnabled,
        logo: logoByte,
        isSetupComplete: true,
        retailStoreType: selectedRetailStoreType,
        restaurantStoreType: selectedRestaurantStoreType,
      );
      await _businessDetailsRepo.save(details);
      await _seedStoreTypeAttributeDefaults();

      // 7. Save to StoreSettingsService for use in receipts
      final storeSettings = StoreSettingsService();
      await storeSettings.saveAllSettings(
        storeName: storeName,
        ownerName: ownerName,
        address: address,
        city: city,
        state: state,
        pincode: pincode,
        phone: phone,
        email: email,
        gstNumber: gstin,
      );

      // 8. Generate and cache device ID on first registration
      await DeviceIdService.init();

      // 9. Mark setup complete in AppConfig
      await AppConfig.setSetupComplete(true);

      // 10. WF-6: the mode was not set when the app started, so startup ran
      // none of the mode's services (settings, Restaurant session lifecycle,
      // auto-backup, LAN server, notifications). Start them now, before the
      // wizard navigates on — once per process. Setup itself is saved; a
      // failure here only means they start at the next launch.
      try {
        await ModeServices.start();
      } catch (e, logStack) {
        AppLogger.warning(
          module: LogModule.settings,
          event: 'SETUP_WIZARD_MODE_START_FAILED',
          title: 'Setup wizard mode services not started',
          error: e,
          stack: logStack,
        );
      }

      isSetupComplete = true;
    } catch (e) {
      errorMessage = 'Failed to complete setup: $e';
      rethrow; // Re-throw so the UI can handle it
    } finally {
      isLoading = false;
    }
  }


  @action
  Future<void>pickLogo()async{
    try{
      final ImagePicker picker = ImagePicker();

      // Same cap as every other logo picker (ImagePickerService.pickLogoImage):
      // a full-size phone photo decodes to ~48 MB and was stored as-is.
      final XFile ? image = await picker.pickImage(
          source: ImageSource.gallery,
          imageQuality: 85,
          maxWidth: 800,
          maxHeight: 800,
      );
      if(image != null){
        final bytes = await image.readAsBytes();
      setLogo(bytes);
      }

    }catch(e){
      errorMessage = 'Failed to pick image $e';
    }
  }

  @action
  Future<void> resetSetup() async {
    isLoading = true;
    try {
      await _businessTypeRepo.clearAll();
      await _businessDetailsRepo.clearAll();
      await _taxDetailsRepo.clearAll();

      // Reset all observable values
      currentStep = 0;
      selectedBusinessTypeId = null;
      selectedBusinessTypeName = null;
      storeName = '';
      ownerName = '';
      phone = '';
      email = '';
      address = '';
      gstin = '';
      pan = '';
      foodLicenseNo = '';
      city = '';
      state = '';
      country = '';
      pincode = '';
      logoByte = null;
      isRegisteredForTax = true;
      taxEnabled = true;
      isSetupComplete = false;

      // Reset tax observables
      taxInclusiveRestaurant = true;
      taxInclusive = true;
      taxRate = 0.0;
      taxName = 'GST';
      taxPlaceOfSupply = null;
      taxApplyOnDelivery = false;
      taxNotes = null;
    } catch (e) {
      errorMessage = 'Failed to reset setup: $e';
    } finally {
      isLoading = false;
    }
  }

  // ==================== HELPER METHODS ====================

  /// Top-level business type code sent to the server (`restaurant` / `retail`).
  /// Equals [selectedBusinessTypeId], which already uses those exact strings.
  String get businessTypeCode => selectedBusinessTypeId ?? 'restaurant';

  /// Sub-type code sent to the server as `businesssubtype`. Reads the relevant
  /// store-type selection for the active type; falls back to 'other' so signup
  /// never sends an empty sub-type (both master tables define an 'other' row).
  String get businessSubtypeCode => selectedBusinessTypeId == 'retail'
      ? (selectedRetailStoreType ?? 'other')
      : (selectedRestaurantStoreType ?? 'other');

  /// Assembles the self-signup request body from the store details already
  /// captured in the wizard. Sent to the request-otp endpoint.
  Map<String, dynamic> buildSignupBody() => {
        'customername': storeName,
        'businesstype': businessTypeCode,
        'businesssubtype': businessSubtypeCode,
        'businesscategory':
            LicenseApiService.businessCategoryFor(businessTypeCode),
        'ownername': ownerName,
        'contactperson': ownerName,
        'email': email,
        'phone': phone,
        'gstin': gstin,
        'panno': pan,
        'addressline1': address,
        'city': city,
        'state': state,
        'country': country,
        'pincode': pincode,
      };

  String _getDescriptionForType(String typeId) {
    final type = businessTypes.firstWhere(
      (t) => t['id'] == typeId,
      orElse: () => {'description': 'Other business types'},
    );
    return type['description'] ?? 'Other business types';
  }

  String _getIconForType(String typeId) {
    final type = businessTypes.firstWhere(
      (t) => t['id'] == typeId,
      orElse: () => {'icon': 'category'},
    );
    return type['icon'] ?? 'category';
  }
}
