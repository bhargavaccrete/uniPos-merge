import 'package:hive_ce/hive.dart';
import '../models/common/business_details.dart';

/// Repository for BusinessDetails - handles only Hive CRUD operations
/// No UI logic, no MobX - just database operations
class BusinessDetailsRepository {
  static const String _boxName = 'businessDetailsBox';
  static const String _key = 'businessDetails';

  Box<BusinessDetails> get _box => Hive.box<BusinessDetails>(_boxName);

  // CREATE / UPDATE
  Future<void> save(BusinessDetails details) async {
    await _box.put(_key, details);
  }

  // READ
  BusinessDetails? get() {
    return _box.get(_key);
  }

  // Does this business use tax features right now? Set during onboarding's
  // tax-registration question. Prefer TaxFeature.enabled at call sites.
  bool get isTaxEnabled => get()?.taxEnabled ?? true;

  // The one post-setup writer for tax registration. Sets the legal flag and
  // the behavioural flag together, exactly as onboarding's Yes/No question
  // does — no screen exposes them separately yet.
  Future<void> saveTaxRegistration(bool registered) async {
    final current = get();
    if (current == null) return;
    await save(
      current.copyWith(
        isRegisteredForTax: registered,
        taxEnabled: registered,
      ),
    );
  }

  // READ - check exists
  bool exists() {
    return _box.containsKey(_key);
  }

  // DELETE
  Future<void> delete() async {
    await _box.delete(_key);
  }

  // CLEAR ALL
  Future<void> clearAll() async {
    await _box.clear();
  }
}