import 'dart:typed_data';

/// What the customer-facing screen shows. Built on the cashier side and sent
/// across engines as a plain map, so the customer screen never opens Hive or
/// any store. Money values arrive already formatted.
enum CustomerDisplayMode { idle, cart, paid }

class CustomerDisplayLine {
  final String name;
  final String detail;
  final int quantity;
  final String amount;

  const CustomerDisplayLine({
    required this.name,
    this.detail = '',
    required this.quantity,
    required this.amount,
  });

  Map<String, Object?> toMap() =>
      {'name': name, 'detail': detail, 'qty': quantity, 'amount': amount};

  factory CustomerDisplayLine.fromMap(Map<Object?, Object?> m) =>
      CustomerDisplayLine(
        name: m['name'] as String? ?? '',
        detail: m['detail'] as String? ?? '',
        quantity: (m['qty'] as num?)?.toInt() ?? 0,
        amount: m['amount'] as String? ?? '',
      );
}

class CustomerDisplayTotal {
  final String label;
  final String value;
  final bool isGrandTotal;

  const CustomerDisplayTotal(this.label, this.value,
      {this.isGrandTotal = false});

  Map<String, Object?> toMap() =>
      {'label': label, 'value': value, 'grand': isGrandTotal};

  factory CustomerDisplayTotal.fromMap(Map<Object?, Object?> m) =>
      CustomerDisplayTotal(
        m['label'] as String? ?? '',
        m['value'] as String? ?? '',
        isGrandTotal: m['grand'] as bool? ?? false,
      );
}

class CustomerDisplaySnapshot {
  final CustomerDisplayMode mode;
  final String storeName;
  final Uint8List? logo;
  final List<CustomerDisplayLine> lines;
  final List<CustomerDisplayTotal> totals;
  final String paidAmount;

  /// UPI "scan to pay" QR (PNG) shown at settle when UPI is selected.
  final Uint8List? upiQr;
  final String upiCaption;

  const CustomerDisplaySnapshot({
    required this.mode,
    this.storeName = '',
    this.logo,
    this.lines = const [],
    this.totals = const [],
    this.paidAmount = '',
    this.upiQr,
    this.upiCaption = '',
  });

  Map<String, Object?> toMap() => {
        'mode': mode.name,
        'storeName': storeName,
        'logo': logo,
        'lines': [for (final l in lines) l.toMap()],
        'totals': [for (final t in totals) t.toMap()],
        'paid': paidAmount,
        'upiQr': upiQr,
        'upiCaption': upiCaption,
      };

  factory CustomerDisplaySnapshot.fromMap(Map<Object?, Object?> m) {
    final modeName = m['mode'] as String?;
    return CustomerDisplaySnapshot(
      mode: CustomerDisplayMode.values.firstWhere(
        (e) => e.name == modeName,
        orElse: () => CustomerDisplayMode.idle,
      ),
      storeName: m['storeName'] as String? ?? '',
      logo: m['logo'] as Uint8List?,
      lines: [
        for (final l in (m['lines'] as List?) ?? const [])
          CustomerDisplayLine.fromMap(l as Map<Object?, Object?>),
      ],
      totals: [
        for (final t in (m['totals'] as List?) ?? const [])
          CustomerDisplayTotal.fromMap(t as Map<Object?, Object?>),
      ],
      paidAmount: m['paid'] as String? ?? '',
      upiQr: m['upiQr'] as Uint8List?,
      upiCaption: m['upiCaption'] as String? ?? '',
    );
  }
}
