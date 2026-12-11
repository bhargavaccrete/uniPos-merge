import 'package:flutter/services.dart';

/// Removes secrets and personal data from everything a log entry holds,
/// BEFORE it is printed or saved. A safety net: callers must still pass IDs
/// only, never customer names, phone numbers or PINs.
///
/// Masked by key name ("key: value" / "key=value", any case, quoted or not):
///   password, otp, pin, pinNo, token, secret, authorization, cookie, api key,
///   upi, account number, ifsc, aadhaar, pan, card, photo / image, base64
/// Masked by pattern anywhere in text:
///   Bearer / Basic credentials, JWTs, data: URLs, long base64 / hex (PIN
///   hashes), emails and UPI ids, tel: links, card-like and Aadhaar-like
///   numbers, Indian mobiles and +international numbers, GSTIN, PAN; URL
///   query values removed.
/// Kept on purpose: version strings, ISO timestamps, invoice numbers such as
/// INV-00042, SKUs, UUIDs and code paths.
///
/// Known limits: names and addresses are not detected; a plain 10-digit
/// number starting 6-9 or a 12-digit number is always masked even if it is an
/// ID or a barcode.
abstract final class LogMasker {
  static const int rawCap = 16 * 1024; // cut very large input before regexes
  static const int textMax = 1000;
  static const int titleMax = 120;
  static const int stackFrames = 20;
  static const String removed = '[removed]';

  // Keys allowed in LogEvent.extra; anything else is dropped.
  static const allowedExtraKeys = {
    'invoiceNo',
    'saleId',
    'productId',
    'variantId',
    'sku',
    'qty',
    'amount',
    'paymentMethod',
    'printerType',
    'paperSize',
    'boxName',
    'fileName',
    'count',
    'expected',
    'actual',
    'path',
  };

  /// Masks and caps free text. Never throws: returns [removed] instead.
  static String? text(String? value, {int max = textMax}) {
    if (value == null) return null;
    try {
      var s = value.length > rawCap ? value.substring(0, rawCap) : value;
      s = mask(s);
      if (s.length > max) s = '${s.substring(0, max)}…';
      return s;
    } catch (_) {
      return removed;
    }
  }

  /// The top [stackFrames] lines of a stack trace, masked.
  static String? stack(StackTrace? trace) {
    if (trace == null) return null;
    try {
      final lines = trace.toString().trimRight().split('\n');
      final top = lines.take(stackFrames).join('\n');
      return mask(top.length > rawCap ? top.substring(0, rawCap) : top);
    } catch (_) {
      return removed;
    }
  }

  /// A readable, masked description of a caught error. PlatformException
  /// details are never included.
  static String? describe(Object? error) {
    if (error == null) return null;
    try {
      final String raw;
      if (error is PlatformException) {
        raw = 'PlatformException(${error.code}, ${error.message})';
      } else {
        raw = '${error.runtimeType}: $error';
      }
      return text(raw);
    } catch (_) {
      return removed;
    }
  }

  /// Only allow-listed keys; strings masked and capped, numbers / bools kept.
  static Map<String, Object?> extra(Map<String, Object?>? input) {
    if (input == null || input.isEmpty) return const {};
    final out = <String, Object?>{};
    input.forEach((key, value) {
      if (!allowedExtraKeys.contains(key) || value == null) return;
      try {
        if (value is num || value is bool) {
          out[key] = value;
        } else if (value is Iterable) {
          out[key] = value.take(20).map((v) => text('$v', max: 60)).toList();
        } else if (key == 'path') {
          out[key] = text(stripQuery('$value'), max: 200);
        } else {
          out[key] = text('$value', max: 200);
        }
      } catch (_) {
        out[key] = removed;
      }
    });
    return out;
  }

  /// "/mobile/customers?search=ramesh" → "/mobile/customers".
  static String stripQuery(String path) {
    final i = path.indexOf(RegExp(r'[?#]'));
    return i < 0 ? path : path.substring(0, i);
  }

  // ─── Patterns ───────────────────────────────────────────────────────────

  static final _dataUrl = RegExp(
    r'data:[\w/+.-]*;base64,[A-Za-z0-9+/=]+',
    caseSensitive: false,
  );

  // "?key=value&…" after a path or URL.
  static final _query = RegExp(
    r'(?<=[\w/])\?[\w\-\[\].]+=[^\s"'
    "'"
    r',)]*',
  );

  static final _authScheme = RegExp(
    r'\b(Bearer|Basic)\s+[A-Za-z0-9\-._~+/]+=*',
    caseSensitive: false,
  );

  static final _jwt = RegExp(
    r'eyJ[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]*',
  );

  // Key must END with the word, so shipping=, mapping:, discount: are kept.
  static final _secretKeyValue = RegExp(
    r'''\b([a-z_]*(?:password|passwd|pwd|otp|mpin|pin|pin_?no|cvv|token|secret|authorization|cookie|api[_-]?key|upi(?:_?id)?|account_?(?:no|number)|ifsc(?:_?code)?|aadha?ar(?:_?(?:no|number))?|pan(?:_?(?:no|number))?|card_?(?:no|number)?|photo|photos|image|images|base64))(["']?\s*[:=]\s*)("[^"]*"?|'[^']*'?|\[[^\]]*\]?|[^\s"',&}\]]+)''',
    caseSensitive: false,
  );

  // Long base64 (needs a digit and an upper-case letter, so code paths with
  // '_' or '.' are not hit) and long hex.
  static final _base64 = RegExp(
    r'(?<![A-Za-z0-9+/])(?=[A-Za-z0-9+/]*\d)(?=[A-Za-z0-9+/]*[A-Z])[A-Za-z0-9+/]{40,}={0,2}',
  );
  static final _hex = RegExp(r'\b[0-9a-fA-F]{40,}\b');

  static final _email = RegExp(r'[\w.+-]+@[\w-]+(?:\.[\w-]+)*');

  static final _telUri = RegExp(r'tel:[^\s,;)\]}"]+', caseSensitive: false);

  // 16-digit (4-4-4-4) and 15-digit (4-6-5) card-like numbers.
  static final _card16 = RegExp(r'(?<!\d)(?:\d{4}[ -]?){3}\d{4}(?!\d)');
  static final _card15 = RegExp(r'(?<!\d)\d{4}[ -]?\d{6}[ -]?\d{5}(?!\d)');

  // 12-digit Aadhaar-like numbers (4-4-4, spaces or dashes allowed).
  static final _aadhaar = RegExp(r'(?<!\d)\d{4}[\s-]?\d{4}[\s-]?\d{4}(?!\d)');

  // Indian mobiles: 10 digits starting 6-9, optional +91 / 0091 / 91 / 0.
  static final _indianMobile = RegExp(
    r'(?<![\d+])(?:(?:\+|00)?91[\s-]?|0)?[6-9]\d{4}[\s-]?\d{5}(?!\d)',
  );

  // "+" then 8 to 15 digits, with spaces, dashes, dots or brackets.
  static final _internationalPhone = RegExp(
    r'(?<![\w+])\+\d(?:[\s\-.()]{0,2}\d){7,14}(?!\d)',
  );

  static final _pan = RegExp(r'\b[A-Z]{5}\d{4}[A-Z]\b');

  // GSTIN: 2-digit state + PAN + entity + Z + check, e.g. 27ABCDE1234F1Z5.
  static final _gstin = RegExp(r'\b\d{2}[A-Z]{5}\d{4}[A-Z][0-9A-Z]Z[0-9A-Z]\b');

  /// The masking itself (no length cap). Public for tests.
  static String mask(String s) => s
      .replaceAll(_dataUrl, 'data:***')
      .replaceAll(_query, '')
      .replaceAllMapped(_authScheme, (m) => '${m[1]} ***')
      .replaceAll(_jwt, '***')
      .replaceAllMapped(_secretKeyValue, (m) {
        final value = m[3]!;
        final quote = value.startsWith('"') || value.startsWith("'")
            ? value[0]
            : '';
        return '${m[1]}${m[2]}$quote***$quote';
      })
      .replaceAll(_base64, '***')
      .replaceAll(_hex, '***')
      .replaceAll(_email, '***')
      .replaceAll(_telUri, 'tel:***')
      .replaceAll(_card16, '***')
      .replaceAll(_card15, '***')
      .replaceAll(_aadhaar, '***')
      .replaceAll(_indianMobile, '***')
      .replaceAll(_internationalPhone, '***')
      .replaceAll(_gstin, '***')
      .replaceAll(_pan, '***');
}
