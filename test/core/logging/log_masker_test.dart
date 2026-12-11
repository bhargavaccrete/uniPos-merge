import 'package:billberrylite/core/logging/log_masker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String m(String s) => LogMasker.mask(s);

  group('masks by key', () {
    test('password / otp / token / pin', () {
      expect(m('password=abc123'), 'password=***');
      expect(m('"otp": "1234"'), '"otp": "***"');
      expect(m('accessToken: xyz.abc'), 'accessToken: ***');
      expect(m("mpin='9999'"), "mpin='***'");
      expect(m('"password": "two words"'), '"password": "***"');
    });

    test('upi, account, ifsc, aadhaar, pan, card, photo', () {
      expect(m('upi_id=ramesh@okaxis'), 'upi_id=***');
      expect(m('account_number: 123456789012'), 'account_number: ***');
      expect(m('ifsc=SBIN0001234'), 'ifsc=***');
      expect(m('aadhaar: 1234'), 'aadhaar: ***');
      expect(m('pan_number=ABCDE1234F'), 'pan_number=***');
      expect(m('images: [data:x]'), 'images: ***');
    });

    test('keeps harmless keys', () {
      expect(m('shipping=12'), 'shipping=12');
      expect(m('mapping: a'), 'mapping: a');
      expect(m('discount: 5'), 'discount: 5');
      expect(m('company: Accrete'), 'company: Accrete');
    });
  });

  group('masks by pattern', () {
    test('Bearer / Basic / JWT', () {
      expect(m('Authorization Bearer abc.def-ghi'), contains('Bearer ***'));
      expect(m('Basic dXNlcjpwYXNz'), 'Basic ***');
      expect(
        m('token eyJhbGciOiJIUzI1.eyJzdWIiOiIxMjM0.abcDEF_123'),
        'token ***',
      );
    });

    test('data URL and long base64', () {
      expect(
        m('img data:image/jpeg;base64,/9j/4AAQSkZJRgABAQ== end'),
        'img data:*** end',
      );
      expect(m('x QWxhZGRpbjpvcGVuIHNlc2FtZQ9876543210abcdXYZ== y'), 'x *** y');
    });

    test('email and UPI id', () {
      expect(m('mail ramesh.k@gmail.com now'), 'mail *** now');
      expect(m('paid to shop@okhdfc'), 'paid to ***');
    });

    test('phones and tel links', () {
      expect(m('call 9876543210'), 'call ***');
      expect(m('+91 98765-43210'), '***');
      expect(m('09876543210'), '***');
      expect(m('+44 20 7946 0958'), '***');
      expect(
        m('Could not launch tel:+919876543210'),
        'Could not launch tel:***',
      );
    });

    test('card, Aadhaar, PAN', () {
      expect(m('card 4111 1111 1111 1111'), 'card ***');
      expect(m('4111111111111111'), '***');
      expect(m('id 1234 5678 9012'), 'id ***');
      expect(m('pan ABCDE1234F ok'), 'pan *** ok');
    });

    test('query strings are removed', () {
      expect(
        m('GET /mobile/customers?search=ramesh&page=1 failed'),
        'GET /mobile/customers failed',
      );
      expect(LogMasker.stripQuery('/a/b?x=1'), '/a/b');
    });
  });

  test('keeps versions, codes, ids, timestamps and code paths', () {
    const keep = [
      'app 1.0.0+1',
      'status 404',
      'invoice INV-0042 and SR-2026-0013',
      '2026-12-08T10:42:15.120Z',
      'epoch 1760600000000',
      'package:billberrylite/van_app/features/sales/stores/new_sale_store.dart:188:5',
      'Null check operator used on a null value',
    ];
    for (final s in keep) {
      expect(m(s), s, reason: s);
    }
  });

  test('text caps length; stack keeps 20 lines', () {
    expect(LogMasker.text('word ' * 300)!.length, LogMasker.textMax + 1);
    final trace = StackTrace.fromString(
      List.generate(40, (i) => '#$i frame').join('\n'),
    );
    expect(LogMasker.stack(trace)!.split('\n').length, 20);
  });

  test('describe drops PlatformException details', () {
    final p = PlatformException(
      code: 'X',
      message: 'm',
      details: 'secret 9876543210',
    );
    expect(LogMasker.describe(p), 'PlatformException(X, m)');
  });

  test('extra keeps only allowed POS keys, masks values', () {
    final out = LogMasker.extra({
      'invoiceNo': 'INV-00042',
      'amount': 4032.0,
      'paymentMethod': 'cash',
      'customerName': 'Ramesh',
      'phone': '9876543210',
      'body': {'name': 'Ramesh'},
    });
    expect(out.keys,
        unorderedEquals(['invoiceNo', 'amount', 'paymentMethod']));
    expect(out['invoiceNo'], 'INV-00042');
    expect(out['amount'], 4032.0);
  });

  test('POS secrets: staff pinNo, admin PIN hash, GSTIN', () {
    expect(m('pinNo: 4321'), 'pinNo: ***');
    expect(
        m('hash 5e884898da28047151d0e56f8dc6292773603d0d6aabbdd62a11ef721d1542d8'),
        'hash ***');
    expect(m('GSTIN 27ABCDE1234F1Z5 on bill'), 'GSTIN *** on bill');
  });
}
