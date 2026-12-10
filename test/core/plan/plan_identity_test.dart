import 'package:flutter_test/flutter_test.dart';
import 'package:billberrylite/core/plan/entitlements.dart';
import 'package:billberrylite/domain/services/common/manifest_service.dart';

/// Plan identity carried by the signed manifest (2026-12-09): plancode,
/// planname and the effective entitlement version. These drive the
/// Plan & Limits screen and must be replaced wholesale on a plan change.
void main() {
  tearDown(() => Entitlements.instance.clear());

  test('exposes plan code / name / version after load', () {
    Entitlements.instance.loadFromManifest(const ManifestData(
      entitlements: {'billing': true, 'billing.tables.max': 10},
      license: {'status': 2, 'maxOfflineDays': 14},
      version: 7,
      planCode: 'GOLD',
      planName: 'Gold',
    ));
    final e = Entitlements.instance;
    expect(e.planCode, 'GOLD');
    expect(e.planName, 'Gold');
    expect(e.version, 7);
    expect(e.entries['billing.tables.max'], 10);
    expect(e.licenseBlock['maxOfflineDays'], 14);
  });

  test('a plan swap fully replaces identity and entries', () {
    Entitlements.instance.loadFromManifest(const ManifestData(
      entitlements: {'billing.tables.max': 10, 'inventory': true},
      license: {'status': 2},
      version: 7,
      planCode: 'GOLD',
      planName: 'Gold',
    ));
    Entitlements.instance.loadFromManifest(const ManifestData(
      entitlements: {'billing.tables.max': 4},
      license: {'status': 2},
      version: 8,
      planCode: 'SILVER',
      planName: 'Silver',
    ));
    final e = Entitlements.instance;
    expect(e.planCode, 'SILVER');
    expect(e.version, 8);
    expect(e.limit('billing.tables.max'), 4);
    expect(e.entries.containsKey('inventory'), isFalse);
  });

  test('older manifests without plan fields stay null-safe', () {
    Entitlements.instance.loadFromManifest(const ManifestData(
      entitlements: {'billing': true},
      license: {},
      version: 3,
    ));
    expect(Entitlements.instance.planCode, isNull);
    expect(Entitlements.instance.planName, isNull);
    expect(Entitlements.instance.version, 3);
  });

  test('clear() resets identity', () {
    Entitlements.instance.loadFromManifest(const ManifestData(
      entitlements: {'billing': true},
      license: {},
      version: 5,
      planCode: 'GOLD',
      planName: 'Gold',
    ));
    Entitlements.instance.clear();
    expect(Entitlements.instance.planCode, isNull);
    expect(Entitlements.instance.version, 0);
    expect(Entitlements.instance.hasManifest, isFalse);
  });
}
