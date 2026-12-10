import 'package:billberrylite/util/common/country_state_city_data.dart';
import 'package:flutter_test/flutter_test.dart';

// The country/state/city dropdowns (setup wizard, store settings) read a
// bundled JSON asset. When the package that used to ship it was removed, every
// dropdown went empty with no error — these guard the asset itself.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final data = CountryStateCityData.instance;

  test('bundled dataset loads and lists countries', () async {
    final countries = await data.countries();
    expect(countries.length, greaterThan(200));
    expect(countries, contains('India'));
  });

  test('states and cities cascade for India', () async {
    final states = await data.states('India');
    expect(states, contains('Gujarat'));
    final cities = await data.cities('India', 'Gujarat');
    expect(cities, contains('Ahmedabad'));
  });
}
