import 'dart:convert';
import 'package:flutter/foundation.dart' show compute, debugPrint;
import 'package:flutter/services.dart' show rootBundle;

List<dynamic> _decodeCountries(String jsonStr) =>
    jsonDecode(jsonStr) as List<dynamic>;

/// Loads the bundled country → state → city dataset (`assets/data/country.json`)
/// and exposes clean,
/// alphabetically-sorted name lists for cascading dropdowns.
///
/// The JSON is decoded once and cached. Names are returned WITHOUT the emoji
/// prefix the picker widget adds, so what we store stays clean ("India", not
/// "🇮🇳    India").
class CountryStateCityData {
  CountryStateCityData._();
  static final CountryStateCityData instance = CountryStateCityData._();

  // Our own copy of the dataset from country_state_city_picker 1.2.8. That
  // package was dropped as "unused", which silently removed this asset and
  // left every country/state/city dropdown empty — so the file now ships with
  // the app and no longer depends on that package.
  static const _assetPath = 'assets/data/country.json';

  List<dynamic>? _raw;
  Future<void>? _loading;

  // ~7.8 MB of JSON: decoded off the UI thread, shared by concurrent callers,
  // and retried on the next call if it fails.
  Future<void> _ensureLoaded() {
    if (_raw != null) return Future.value();
    return _loading ??= () async {
      try {
        final jsonStr = await rootBundle.loadString(_assetPath, cache: false);
        _raw = await compute(_decodeCountries, jsonStr);
      } catch (e) {
        debugPrint('Country data load failed: $e');
        rethrow;
      } finally {
        _loading = null;
      }
    }();
  }

  /// All country names, sorted & de-duplicated.
  Future<List<String>> countries() async {
    await _ensureLoaded();
    return _cleanSorted(_raw!.map((c) => c['name'] as String?));
  }

  /// States within [country], sorted & de-duplicated. Empty if not found.
  Future<List<String>> states(String country) async {
    await _ensureLoaded();
    final c = _findCountry(country);
    if (c == null) return [];
    final states = (c['state'] as List?) ?? const [];
    return _cleanSorted(states.map((s) => s['name'] as String?));
  }

  /// Cities within [country] → [state], sorted & de-duplicated. Empty if not found.
  Future<List<String>> cities(String country, String state) async {
    await _ensureLoaded();
    final c = _findCountry(country);
    if (c == null) return [];
    final states = (c['state'] as List?) ?? const [];
    final st = states.firstWhere(
      (s) => (s['name'] as String?)?.trim() == state.trim(),
      orElse: () => null,
    );
    if (st == null) return [];
    final cities = (st['city'] as List?) ?? const [];
    return _cleanSorted(cities.map((ci) => ci['name'] as String?));
  }

  /// Trims, drops blanks, removes case-insensitive duplicates (the source
  /// dataset repeats some names — e.g. "Gandhinagar" twice under Gujarat), sorts.
  List<String> _cleanSorted(Iterable<String?> names) {
    final seen = <String>{};
    final out = <String>[];
    for (final raw in names) {
      final name = raw?.trim() ?? '';
      if (name.isEmpty) continue;
      if (seen.add(name.toLowerCase())) out.add(name);
    }
    out.sort();
    return out;
  }

  dynamic _findCountry(String country) => _raw!.firstWhere(
        (e) => (e['name'] as String?)?.trim() == country.trim(),
        orElse: () => null,
      );
}
