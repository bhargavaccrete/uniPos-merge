import 'package:flutter_test/flutter_test.dart';
import 'package:billberrylite/util/retail/variant_value_order.dart';

void main() {
  List<String> sorted(List<String> v) => [...v]..sort(compareVariantValues);

  test('shoe sizes sort by number, not by text', () {
    expect(sorted(['UK 10', 'UK 8', 'UK 11', 'UK 7', 'UK 9']), [
      'UK 7',
      'UK 8',
      'UK 9',
      'UK 10',
      'UK 11',
    ]);
  });

  test('clothing sizes sort small to large', () {
    expect(sorted(['XL', 'S', 'XXL', 'M', 'L', 'XS']), [
      'XS',
      'S',
      'M',
      'L',
      'XL',
      'XXL',
    ]);
  });

  test('plain numbers and decimals', () {
    expect(sorted(['10', '9.5', '2', '100ml', '50ml']), [
      '2',
      '9.5',
      '10',
      '50ml',
      '100ml',
    ]);
  });

  test('colours alphabetical, case-insensitive', () {
    expect(sorted(['White', 'black', 'Red']), ['black', 'Red', 'White']);
  });

  test('SKU numbers in order', () {
    expect(sorted(['FOO-000010', 'FOO-000002', 'FOO-000001']), [
      'FOO-000001',
      'FOO-000002',
      'FOO-000010',
    ]);
  });
}
