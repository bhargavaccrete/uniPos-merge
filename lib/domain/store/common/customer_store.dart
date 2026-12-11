import 'package:billberrylite/core/logging/logging.dart';
import 'package:mobx/mobx.dart';
import '../../../core/config/app_config.dart';
import '../../../core/plan/plan_enforcement.dart';
import '../../../data/models/common/customer_model_125.dart';
import '../../../data/repositories/common/customer_repository.dart';
import '../../../core/plan/mode_keys.dart';

part 'customer_store.g.dart';

class CustomerStore = _CustomerStore with _$CustomerStore;

abstract class _CustomerStore with Store, StoreErrorLog {
  @override
  LogModule get logModule => LogModule.customer;

  final CustomerRepository _repository;

  _CustomerStore(this._repository);

  @observable
  ObservableList<Customer> customers = ObservableList<Customer>();

  @observable
  ObservableList<Customer> searchResults = ObservableList<Customer>();

  @observable
  bool isLoading = false;

  @observable
  String? errorMessage;

  @observable
  String searchQuery = '';

  @observable
  Customer? selectedCustomer;

  // ==================== COMPUTED ====================

  @computed
  List<Customer> get filteredCustomers {
    if (searchQuery.isEmpty) return customers;
    final lowerQuery = searchQuery.toLowerCase();
    return customers.where((customer) {
      final name = customer.name?.toLowerCase() ?? '';
      final phone = customer.phone?.toLowerCase() ?? '';
      return name.contains(lowerQuery) || phone.contains(lowerQuery);
    }).toList();
  }

  @computed
  int get totalCustomers => customers.length;

  @computed
  int get customerCount => customers.length;

  @computed
  bool get hasSelection => selectedCustomer != null;

  @computed
  List<Customer> get topCustomersByPoints {
    final sorted = customers.toList();
    sorted.sort((a, b) => b.loyaltyPoints.compareTo(a.loyaltyPoints));
    return sorted.take(10).toList();
  }

  @computed
  List<Customer> get frequentCustomers {
    final sorted = customers.toList();
    sorted.sort((a, b) => b.totalVisites.compareTo(a.totalVisites));
    return sorted.take(10).toList();
  }

  /// Most recently transacted customers, newest first — what the checkout
  /// picker offers before anything is typed. `lastVisitAt` is stamped by
  /// `updatePurchaseAmount`/`incrementVisitCount`; ISO-8601 sorts
  /// chronologically as a string, and a customer who has never bought falls
  /// back to when they were created.
  @computed
  List<Customer> get recentCustomers {
    final sorted = customers.toList();
    sorted.sort(
      (a, b) => (b.lastVisitAt ?? b.createdAt).compareTo(
        a.lastVisitAt ?? a.createdAt,
      ),
    );
    return sorted.take(8).toList();
  }

  @computed
  double get totalOutstandingCredit {
    return customers.fold(0.0, (sum, c) => sum + c.creditBalance);
  }

  @computed
  int get customersWithCreditCount {
    return customers.where((c) => c.creditBalance > 0).length;
  }

  // ==================== CUSTOMER OPERATIONS ====================

  @action
  Future<void> loadCustomers() async {
    try {
      isLoading = true;
      errorMessage = null;
      final loadedCustomers = await _repository.getAllCustomers();
      customers = ObservableList.of(loadedCustomers);
    } catch (e, s) {
      errorMessage = logFailure('CUSTOMERS_LOAD_FAILED', 'Failed to load customers', e, s);
    } finally {
      isLoading = false;
    }
  }

  @action
  Future<void> refresh() async {
    await loadCustomers();
  }

  @action
  Future<bool> addCustomer(Customer customer) async {
    try {
      // Plan gate — customer module + cap (also covers on-the-fly creation at
      // checkout). Availability = module flag; the cap only bites when positive.
      // Unified store: ModeKeys picks the mode's own key so each side reads its
      // own plan (restaurant `customers`, retail `retail.customers`). Each is a
      // no-op until that mode has a manifest.
      final moduleKey = ModeKeys.customers;
      final maxKey = ModeKeys.customersMax;
      if (!PlanEnforce.allows(moduleKey)) {
        errorMessage = 'Your plan doesn’t include saved customers.';
        return false;
      }
      if (!PlanEnforce.withinLimit(maxKey, customers.length)) {
        final max = PlanEnforce.limit(maxKey);
        errorMessage = 'Customer limit reached (max $max). Upgrade to add more.';
        return false;
      }
      await _repository.addCustomer(customer);
      // Retail shows newest-first, restaurant appends — preserve each side's
      // existing list order.
      if (AppConfig.isRetail) {
        customers.insert(0, customer);
      } else {
        customers.add(customer);
      }
      return true;
    } catch (e, s) {
      errorMessage = logFailure('CUSTOMER_ADD_FAILED', 'Failed to add customer', e, s);
      return false;
    }
  }

  @action
  Future<Customer?> getCustomerById(String customerId) async {
    try {
      return await _repository.getCustomerById(customerId);
    } catch (e, s) {
      errorMessage = logFailure('CUSTOMER_GET_FAILED', 'Failed to get customer', e, s);
      return null;
    }
  }

  @action
  Future<Customer?> getCustomerByPhone(String phone) async {
    try {
      return await _repository.getCustomerByPhone(phone);
    } catch (e, s) {
      errorMessage = logFailure('CUSTOMER_PHONE_GET_FAILED', 'Failed to get customer by phone', e, s);
      return null;
    }
  }

  /// Alias for getCustomerByPhone (retail's original method name)
  Future<Customer?> findByPhone(String phone) => getCustomerByPhone(phone);

  @action
  Future<bool> updateCustomer(Customer updatedCustomer) async {
    try {
      await _repository.updateCustomer(updatedCustomer);
      final index = customers.indexWhere((c) => c.customerId == updatedCustomer.customerId);
      if (index != -1) {
        customers[index] = updatedCustomer;
      }
      return true;
    } catch (e, s) {
      errorMessage = logFailure('CUSTOMER_UPDATE_FAILED', 'Failed to update customer', e, s);
      return false;
    }
  }

  @action
  Future<bool> deleteCustomer(String customerId) async {
    try {
      await _repository.deleteCustomer(customerId);
      customers.removeWhere((c) => c.customerId == customerId);
      if (selectedCustomer?.customerId == customerId) {
        selectedCustomer = null;
      }
      return true;
    } catch (e, s) {
      errorMessage = logFailure('CUSTOMER_DELETE_FAILED', 'Failed to delete customer', e, s);
      return false;
    }
  }

  @action
  Future<bool> updateCustomerVisit({
    required String customerId,
    required String orderType,
    int pointsToAdd = 0,
  }) async {
    try {
      await _repository.updateCustomerVisit(
        customerId: customerId,
        orderType: orderType,
        pointsToAdd: pointsToAdd,
      );
      await loadCustomers(); // Reload to reflect changes
      return true;
    } catch (e, s) {
      errorMessage = logFailure('CUSTOMER_VISIT_UPDATE_FAILED', 'Failed to update customer visit', e, s);
      return false;
    }
  }

  /// Update customer's purchase data after a sale (retail)
  @action
  Future<void> updateAfterPurchase(String customerId, double amount, int points) async {
    // One write: checkout recovery must see it either fully applied or not.
    await _repository.recordPurchase(customerId, amount, points);
    await loadCustomers();
  }

  /// Reverse a purchase after a return (retail). Pass NEGATIVE [amount] and
  /// [points].
  ///
  /// Deliberately not [updateAfterPurchase] with negatives: that also calls
  /// `incrementVisitCount`, so every refund inflated the customer's visit
  /// count. A return is not a visit.
  ///
  /// Credit balances are NOT touched here — the return path settles those
  /// against the specific invoice via `reduceCredit`, because only it knows how
  /// much of the return offsets an outstanding due.
  @action
  Future<void> updateAfterReturn(String customerId, double amount, int points) async {
    await _repository.updatePurchaseAmount(customerId, amount);
    await _repository.addLoyaltyPoints(customerId, points);
    await loadCustomers();
  }

  @action
  Future<bool> addLoyaltyPoints(String customerId, int points) async {
    try {
      await _repository.addLoyaltyPoints(customerId, points);
      await loadCustomers(); // Reload to reflect changes
      return true;
    } catch (e, s) {
      errorMessage = logFailure('LOYALTY_POINTS_ADD_FAILED', 'Failed to add loyalty points', e, s);
      return false;
    }
  }

  @action
  Future<void> redeemCustomerPoints(String customerId, int points) async {
    await _repository.redeemPoints(customerId, points);
    await loadCustomers();
  }

  @action
  Future<List<Customer>> searchCustomers(String query) async {
    try {
      searchQuery = query;
      if (query.isEmpty) {
        searchResults.clear();
        return await _repository.getAllCustomers();
      }
      final results = await _repository.searchCustomers(query);
      searchResults.clear();
      searchResults.addAll(results);
      return results;
    } catch (e, s) {
      errorMessage = logFailure('CUSTOMERS_SEARCH_FAILED', 'Failed to search customers', e, s);
      return [];
    }
  }

  @action
  void setSearchQuery(String query) {
    searchQuery = query;
  }

  @action
  void clearError() {
    errorMessage = null;
  }

  @action
  void selectCustomer(Customer? customer) {
    selectedCustomer = customer;
  }

  @action
  void clearSelection() {
    selectedCustomer = null;
    searchResults.clear();
    searchQuery = '';
  }

  @action
  Future<void> clearAllCustomers() async {
    await _repository.clearAll();
    customers.clear();
    searchResults.clear();
    selectedCustomer = null;
  }

  Future<List<Customer>> getTopCustomers({int limit = 10}) async {
    return await _repository.getTopCustomers(limit: limit);
  }

  @action
  Future<void> updateCustomerGST(String customerId, String gstNumber) async {
    await _repository.updateGst(customerId, gstNumber);
    await loadCustomers();
  }

  @action
  Future<void> updateCustomerCredit(String customerId, double credit) async {
    await _repository.updateCredit(customerId, credit);
    await loadCustomers();
  }

  // ==================== CREDIT SYSTEM (retail only) ====================

  /// Update customer after a credit sale
  @action
  Future<void> updateAfterCreditSale(String customerId, double amount) async {
    // One write: checkout recovery must see it either fully applied or not.
    await _repository.recordCreditSale(customerId, amount);
    await loadCustomers();
  }

  /// Check if customer can make a credit purchase (within credit limit)
  Future<bool> canMakeCreditPurchase(String customerId, double amount) async {
    final customer = await _repository.getCustomerById(customerId);
    if (customer == null) return false;
    if (customer.creditLimit <= 0) return true;
    final newBalance = customer.creditBalance + amount;
    return newBalance <= customer.creditLimit;
  }

  /// Get available credit for a customer
  Future<double> getAvailableCredit(String customerId) async {
    final customer = await _repository.getCustomerById(customerId);
    if (customer == null) return 0;
    if (customer.creditLimit <= 0) return double.infinity;
    final available = customer.creditLimit - customer.creditBalance;
    return available > 0 ? available : 0;
  }

  /// Get customers with outstanding credit balance
  @action
  Future<List<Customer>> getCustomersWithCredit() async {
    return await _repository.getCustomersWithCredit();
  }

  /// Update credit limit for a customer
  @action
  Future<void> updateCreditLimit(String customerId, double creditLimit) async {
    await _repository.updateCreditLimit(customerId, creditLimit);
    await loadCustomers();
  }

  /// Reduce customer credit balance after payment
  @action
  Future<void> reduceCredit(String customerId, double amount) async {
    await _repository.updateCredit(customerId, -amount);
    await loadCustomers();
  }

  /// Add to the customer's credit balance ONLY — no purchase total, no visit.
  ///
  /// For the unpaid part of a part-paid sale: the sale's purchase and visit
  /// are recorded once by [updateAfterPurchase]; [updateAfterCreditSale] would
  /// count them a second time.
  @action
  Future<void> addCredit(String customerId, double amount) async {
    await _repository.updateCredit(customerId, amount);
    await loadCustomers();
  }
}
