import 'package:billberrylite/core/logging/logging.dart';
import 'package:mobx/mobx.dart';
import '../../../core/plan/plan_enforcement.dart';
import '../../../data/models/common/staffModel_310.dart';
import '../../../data/repositories/common/staff_repository.dart';
import '../../../core/plan/mode_keys.dart';

part 'staff_store.g.dart';

class StaffStore = _StaffStore with _$StaffStore;

abstract class _StaffStore with Store, StoreErrorLog {
  @override
  LogModule get logModule => LogModule.staff;

  final StaffRepository _repository;

  _StaffStore(this._repository);

  @observable
  ObservableList<StaffModel> staff = ObservableList<StaffModel>();

  @observable
  bool isLoading = false;

  @observable
  String? errorMessage;

  @observable
  String searchQuery = '';

  @observable
  String? selectedCashierStatus;

  @observable
  bool showActiveOnly = false;

  // Computed properties
  @computed
  List<StaffModel> get filteredStaff {
    var result = staff.toList();

    if (searchQuery.isNotEmpty) {
      final lowercaseQuery = searchQuery.toLowerCase();
      result = result
          .where((s) =>
              s.firstName.toLowerCase().contains(lowercaseQuery) ||
              s.lastName.toLowerCase().contains(lowercaseQuery) ||
              s.userName.toLowerCase().contains(lowercaseQuery))
          .toList();
    }

    if (selectedCashierStatus != null && selectedCashierStatus!.isNotEmpty) {
      result = result
          .where((s) => s.isCashier == selectedCashierStatus)
          .toList();
    }

    if (showActiveOnly) {
      result = result.where((s) => s.isActive == true).toList();
    }

    return result;
  }

  @computed
  List<StaffModel> get activeStaff =>
      staff.where((s) => s.isActive == true).toList();

  @computed
  int get totalStaff => staff.length;

  @computed
  int get activeStaffCount => activeStaff.length;

  // Actions
  @action
  Future<void> loadStaff() async {
    try {
      isLoading = true;
      errorMessage = null;
      final loadedStaff = await _repository.getAllStaff();
      staff = ObservableList.of(loadedStaff);
    } catch (e, s) {
      errorMessage = logFailure('STAFF_LOAD_FAILED', 'Failed to load staff', e, s);
    } finally {
      isLoading = false;
    }
  }

  @action
  Future<void> refresh() async {
    await loadStaff();
  }

  @action
  Future<bool> addStaff(StaffModel newStaff) async {
    try {
      // Plan gate — staff module + user cap. Unified store: ModeKeys picks the
      // mode's own key (restaurant `users`, retail `retail.users`); each is a
      // no-op until that mode has a manifest.
      final moduleKey = ModeKeys.users;
      final maxKey = ModeKeys.usersMax;
      if (!PlanEnforce.allows(moduleKey)) {
        errorMessage = 'Your plan doesn’t include staff management.';
        return false;
      }
      // TODO(backend): confirm whether users.max INCLUDES the admin/owner. We
      // currently cap the staff list at users.max (admin not counted). If the
      // backend spec counts the admin, subtract 1 here. Left as-is until confirmed.
      if (!PlanEnforce.withinLimit(maxKey, staff.length)) {
        final max = PlanEnforce.limit(maxKey);
        errorMessage = 'Staff limit reached (max $max). Upgrade to add more.';
        return false;
      }
      await _repository.addStaff(newStaff);
      staff.add(newStaff);
      return true;
    } catch (e, s) {
      errorMessage = logFailure('STAFF_ADD_FAILED', 'Failed to add staff', e, s);
      return false;
    }
  }

  @action
  Future<StaffModel?> getStaffById(String id) async {
    try {
      return await _repository.getStaffById(id);
    } catch (e, s) {
      errorMessage = logFailure('STAFF_GET_FAILED', 'Failed to get staff', e, s);
      return null;
    }
  }

  @action
  Future<bool> updateStaff(StaffModel updatedStaff) async {
    try {
      await _repository.updateStaff(updatedStaff);
      final index = staff.indexWhere((s) => s.id == updatedStaff.id);
      if (index != -1) {
        staff[index] = updatedStaff;
      }
      return true;
    } catch (e, s) {
      errorMessage = logFailure('STAFF_UPDATE_FAILED', 'Failed to update staff', e, s);
      return false;
    }
  }

  @action
  Future<bool> deleteStaff(String id) async {
    try {
      await _repository.deleteStaff(id);
      staff.removeWhere((s) => s.id == id);
      return true;
    } catch (e, s) {
      errorMessage = logFailure('STAFF_DELETE_FAILED', 'Failed to delete staff', e, s);
      return false;
    }
  }

  @action
  Future<List<StaffModel>> searchStaff(String query) async {
    try {
      return await _repository.searchStaff(query);
    } catch (e, s) {
      errorMessage = logFailure('STAFF_SEARCH_FAILED', 'Failed to search staff', e, s);
      return [];
    }
  }

  @action
  Future<List<StaffModel>> getStaffByCashierStatus(String isCashier) async {
    try {
      return await _repository.getStaffByCashierStatus(isCashier);
    } catch (e, s) {
      errorMessage = logFailure('STAFF_CASHIER_STATUS_GET_FAILED', 'Failed to get staff by cashier status', e, s);
      return [];
    }
  }

  @action
  void setSearchQuery(String query) {
    searchQuery = query;
  }

  @action
  void setCashierStatusFilter(String? status) {
    selectedCashierStatus = status;
  }

  @action
  void setShowActiveOnly(bool value) {
    showActiveOnly = value;
  }

  @action
  void clearFilters() {
    searchQuery = '';
    selectedCashierStatus = null;
    showActiveOnly = false;
  }

  @action
  void clearError() {
    errorMessage = null;
  }
}