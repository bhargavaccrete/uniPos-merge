import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:billberrylite/domain/services/restaurant/customer_display_snapshot.dart';
import 'package:billberrylite/util/color.dart';

/// Runs in the second (customer-screen) Flutter engine. Render-only: it shows
/// whatever snapshot the cashier engine sends and touches no database.
void runCustomerDisplay() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _CustomerDisplayApp());
}

/// "Clean POS" look: light page, primary-blue brand bar, white cards.
class _Palette {
  static const Color page = Color(0xFFF6F8FC);
  static const Color primary = AppColors.primary;
  static const Color card = Color(0xFFFFFFFF);
  static const Color text = AppColors.textPrimary;
  static const Color textSoft = AppColors.textSecondary;
  static const Color line = Color(0xFFE1E7F0);
  static const Color success = AppColors.success;
  static const Color gold = Color(0xFFF5C451);
}

class _CustomerDisplayApp extends StatelessWidget {
  const _CustomerDisplayApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: _Palette.page,
        colorScheme: ColorScheme.fromSeed(seedColor: AppColors.primary),
      ),
      home: const _CustomerDisplayScreen(),
    );
  }
}

class _CustomerDisplayScreen extends StatefulWidget {
  const _CustomerDisplayScreen();

  @override
  State<_CustomerDisplayScreen> createState() => _CustomerDisplayScreenState();
}

class _CustomerDisplayScreenState extends State<_CustomerDisplayScreen> {
  static const _channel = MethodChannel('billberry/customer_display/content');

  CustomerDisplaySnapshot _snapshot = const CustomerDisplaySnapshot(
    mode: CustomerDisplayMode.idle,
  );
  Uint8List? _logo;
  String _storeName = '';

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'update') _apply(call.arguments);
    });
    _channel.invokeMethod<Object?>('ready').then(_apply).catchError((_) {});
  }

  void _apply(Object? raw) {
    if (raw is! Map || !mounted) return;
    final next = CustomerDisplaySnapshot.fromMap(raw);
    setState(() {
      _snapshot = next;
      if (next.logo != null) _logo = next.logo;
      if (next.storeName.isNotEmpty) _storeName = next.storeName;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, c) {
          // One scale for the whole fixed-size customer screen.
          final unit = c.maxHeight / 28;
          final Widget body;
          switch (_snapshot.mode) {
            case CustomerDisplayMode.idle:
              body = _IdleView(snapshot: _snapshot, unit: unit);
            case CustomerDisplayMode.cart:
              body = _CartView(snapshot: _snapshot, unit: unit);
            case CustomerDisplayMode.paid:
              body = _PaidView(snapshot: _snapshot, unit: unit);
          }
          return Column(
            children: [
              // Brand bar stays put on every screen.
              _BrandBar(logo: _logo, storeName: _storeName, unit: unit),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 450),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.03),
                        end: Offset.zero,
                      ).animate(anim),
                      child: child,
                    ),
                  ),
                  child: KeyedSubtree(
                    key: ValueKey(_snapshot.mode),
                    child: body,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ── Brand bar ──────────────────────────────────────────────────────────────

class _BrandBar extends StatelessWidget {
  final Uint8List? logo;
  final String storeName;
  final double unit;

  const _BrandBar({
    required this.logo,
    required this.storeName,
    required this.unit,
  });

  @override
  Widget build(BuildContext context) {
    final logoSize = unit * 2.2;
    return Container(
      width: double.infinity,
      color: _Palette.primary,
      padding: EdgeInsets.fromLTRB(
        unit * 1.2,
        MediaQuery.paddingOf(context).top + unit * 0.6,
        unit * 1.2,
        unit * 0.6,
      ),
      child: Row(
        children: [
          Container(
            width: logoSize,
            height: logoSize,
            padding: EdgeInsets.all(unit * 0.15),
            decoration: BoxDecoration(
              color: _Palette.card,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: logo != null
                ? Image.memory(logo!, fit: BoxFit.contain)
                : Text(
                    storeName.isNotEmpty ? storeName[0].toUpperCase() : '',
                    style: TextStyle(
                      fontSize: unit * 1.1,
                      fontWeight: FontWeight.w800,
                      color: _Palette.primary,
                    ),
                  ),
          ),
          SizedBox(width: unit * 0.6),
          Expanded(
            child: Text(
              storeName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: unit * 1.15,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Idle: floating gold serving dome with steam + welcome ─────────────────

class _IdleView extends StatelessWidget {
  final CustomerDisplaySnapshot snapshot;
  final double unit;

  const _IdleView({required this.snapshot, required this.unit});

  @override
  Widget build(BuildContext context) {
    final name = snapshot.storeName.trim();
    final welcomeStyle = TextStyle(
      fontSize: unit * 2.2,
      fontWeight: FontWeight.w800,
      color: _Palette.text,
    );
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _FloatingDome(width: unit * 11),
          SizedBox(height: unit * 0.6),
          Text.rich(
            TextSpan(
              style: welcomeStyle,
              children: name.isEmpty
                  ? const [TextSpan(text: 'Welcome!')]
                  : [
                      const TextSpan(text: 'Welcome to '),
                      TextSpan(
                        text: name,
                        style: const TextStyle(color: _Palette.primary),
                      ),
                      const TextSpan(text: '!'),
                    ],
            ),
            textAlign: TextAlign.center,
          ),
          SizedBox(height: unit * 0.3),
          Text(
            'Your order details will appear here',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: unit * 0.95, color: _Palette.textSoft),
          ),
        ],
      ),
    );
  }
}

/// Gold serving dome (cloche) that bobs gently, with steam rising from it.
class _FloatingDome extends StatefulWidget {
  final double width;
  const _FloatingDome({required this.width});

  @override
  State<_FloatingDome> createState() => _FloatingDomeState();
}

class _FloatingDomeState extends State<_FloatingDome>
    with TickerProviderStateMixin {
  late final AnimationController _bob = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  )..repeat(reverse: true);
  late final AnimationController _steam = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  )..repeat();

  @override
  void dispose() {
    _bob.dispose();
    _steam.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.width;
    return SizedBox(
      width: w,
      height: w * 0.9, // dome block (0.6) + room for steam above
      child: AnimatedBuilder(
        animation: Listenable.merge([_bob, _steam]),
        builder: (_, _) => CustomPaint(
          painter: _DomePainter(
            lift: Curves.easeInOut.transform(_bob.value),
            steam: _steam.value,
          ),
        ),
      ),
    );
  }
}

class _DomePainter extends CustomPainter {
  final double lift; // 0..1, dome bob
  final double steam; // 0..1, loops
  _DomePainter({required this.lift, required this.steam});

  static const _goldLight = Color(0xFFFFDD85);
  static const _goldDeep = Color(0xFFE2A21F);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = w * 0.6; // dome block height
    final top = size.height - h; // steam room above the block
    final dy = -h * 0.06 * lift;

    // Shadow shrinks as the dome rises.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w / 2, top + h * 0.92),
        width: w * (0.70 - 0.08 * lift),
        height: h * 0.10,
      ),
      Paint()..color = _Palette.primary.withValues(alpha: 0.10),
    );

    canvas.save();
    canvas.translate(0, top + dy);

    // Steam: three soft wisps rising from the knob, staggered, fading out.
    final knob = Offset(w / 2, h * 0.14);
    for (var i = 0; i < 3; i++) {
      final p = (steam + i / 3) % 1.0;
      final x = knob.dx + (i - 1) * w * 0.07;
      final baseY = knob.dy - h * 0.08 - p * top * 0.75;
      final len = h * 0.22;
      final path = Path()..moveTo(x, baseY);
      for (var k = 1; k <= 12; k++) {
        final f = k / 12;
        path.lineTo(
          x + math.sin(f * math.pi * 2 + p * math.pi * 2 + i) * w * 0.018,
          baseY - f * len,
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = _Palette.textSoft.withValues(
            alpha: 0.45 * math.sin(math.pi * p),
          )
          ..style = PaintingStyle.stroke
          ..strokeWidth = h * 0.03
          ..strokeCap = StrokeCap.round,
      );
    }

    // Tray
    final tray = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.12, h * 0.66, w * 0.76, h * 0.09),
      Radius.circular(h * 0.045),
    );
    canvas.drawRRect(tray, Paint()..color = _Palette.primary);

    // Gold dome with a soft vertical gradient for depth.
    final domeRect = Rect.fromLTWH(w * 0.18, h * 0.16, w * 0.64, h * 0.50);
    final dome = Path()
      ..moveTo(w * 0.18, h * 0.66)
      ..arcToPoint(
        Offset(w * 0.82, h * 0.66),
        radius: Radius.elliptical(w * 0.32, h * 0.5),
      );
    canvas.drawPath(
      dome,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_goldLight, _goldDeep],
        ).createShader(domeRect),
    );

    // Shine
    final highlight = Path()
      ..moveTo(w * 0.27, h * 0.62)
      ..arcToPoint(
        Offset(w * 0.45, h * 0.30),
        radius: Radius.elliptical(w * 0.25, h * 0.4),
      );
    canvas.drawPath(
      highlight,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = h * 0.035
        ..strokeCap = StrokeCap.round,
    );

    // Knob
    canvas.drawCircle(knob, h * 0.055, Paint()..color = _Palette.primary);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DomePainter old) =>
      old.lift != lift || old.steam != steam;
}

// ── Cart: item list + totals (+ UPI QR at settle) ──────────────────────────

class _CartView extends StatelessWidget {
  final CustomerDisplaySnapshot snapshot;
  final double unit;

  const _CartView({required this.snapshot, required this.unit});

  @override
  Widget build(BuildContext context) {
    final lines = snapshot.lines;
    // Stable key per line (name + options + occurrence) so a quantity change
    // keeps the row and only a genuinely new line animates in.
    final seen = <String, int>{};
    final keyed = <(String, CustomerDisplayLine)>[];
    for (final l in lines) {
      final base = '${l.name}|${l.detail}';
      final n = seen.update(base, (v) => v + 1, ifAbsent: () => 0);
      keyed.add(('$base#$n', l));
    }
    final newestFirst = keyed.reversed.toList();
    final upiQr = snapshot.upiQr;

    return Padding(
      padding: EdgeInsets.all(unit * 0.8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 3,
            child: _Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: unit * 0.8,
                      vertical: unit * 0.6,
                    ),
                    child: Text(
                      'Your Order (${lines.length})',
                      style: TextStyle(
                        fontSize: unit * 1.1,
                        fontWeight: FontWeight.w700,
                        color: _Palette.primary,
                      ),
                    ),
                  ),
                  const Divider(height: 1, color: _Palette.line),
                  Expanded(
                    child: ListView.separated(
                      // Newest line first, matching the cashier's cart.
                      padding: EdgeInsets.symmetric(vertical: unit * 0.3),
                      itemCount: newestFirst.length,
                      separatorBuilder: (_, _) =>
                          const Divider(height: 1, color: _Palette.line),
                      itemBuilder: (_, i) => _NewLineEntrance(
                        key: ValueKey(newestFirst[i].$1),
                        unit: unit,
                        child: _LineRow(line: newestFirst[i].$2, unit: unit),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(width: unit * 0.8),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 400),
                    child: upiQr != null
                        ? _UpiQrCard(
                            key: const ValueKey('upi'),
                            qr: upiQr,
                            caption: snapshot.upiCaption,
                            unit: unit,
                          )
                        : _CartArt(key: const ValueKey('art'), unit: unit),
                  ),
                ),
                SizedBox(height: unit * 0.6),
                _TotalsCard(totals: snapshot.totals, unit: unit),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  const _Card({required this.child, this.padding});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: _Palette.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _Palette.line),
        boxShadow: [
          BoxShadow(
            color: _Palette.primary.withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Fills the space above the totals: a pulsing order icon and a beating
/// heart, alternating every few seconds. Neutral, so it suits any business.
class _CartArt extends StatefulWidget {
  final double unit;
  const _CartArt({super.key, required this.unit});

  @override
  State<_CartArt> createState() => _CartArtState();
}

class _CartArtState extends State<_CartArt> {
  static const _swapEvery = Duration(seconds: 8);
  Timer? _timer;
  bool _showHeart = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_swapEvery, (_) {
      if (mounted) setState(() => _showHeart = !_showHeart);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 600),
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween(begin: 0.92, end: 1.0).animate(anim),
            child: child,
          ),
        ),
        child: _showHeart
            ? _HeartArt(key: const ValueKey('heart'), unit: widget.unit)
            : _PulseArt(key: const ValueKey('pulse'), unit: widget.unit),
      ),
    );
  }
}

/// Soft rings pulsing out from a blue cart icon.
class _PulseArt extends StatefulWidget {
  final double unit;
  const _PulseArt({super.key, required this.unit});

  @override
  State<_PulseArt> createState() => _PulseArtState();
}

class _PulseArtState extends State<_PulseArt>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.unit * 8;
    final core = size * 0.46;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: _c,
            builder: (_, _) => CustomPaint(
              size: Size.square(size),
              painter: _RingsPainter(_c.value),
            ),
          ),
          Container(
            width: core,
            height: core,
            decoration: const BoxDecoration(
              color: _Palette.primary,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.shopping_cart_rounded,
              color: Colors.white,
              size: core * 0.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _RingsPainter extends CustomPainter {
  final double t; // 0..1, loops
  _RingsPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final base = size.width * 0.23;
    for (var i = 0; i < 3; i++) {
      final p = (t + i / 3) % 1.0;
      canvas.drawCircle(
        c,
        base * (1 + p * 1.15),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * 0.018
          ..color = (i == 2 ? _Palette.gold : _Palette.primary).withValues(
            alpha: 0.7 * (1 - p),
          ),
      );
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) => old.t != t;
}

/// A heart beating gently with gold sparkles and "Made with love".
class _HeartArt extends StatefulWidget {
  final double unit;
  const _HeartArt({super.key, required this.unit});

  @override
  State<_HeartArt> createState() => _HeartArtState();
}

class _HeartArtState extends State<_HeartArt>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// Double "lub-dub" beat.
  static double _beat(double t) {
    if (t < 0.15) return 1 + 0.12 * (t / 0.15);
    if (t < 0.30) return 1.12 - 0.14 * ((t - 0.15) / 0.15);
    if (t < 0.45) return 0.98 + 0.10 * ((t - 0.30) / 0.15);
    if (t < 0.70) return 1.08 - 0.08 * ((t - 0.45) / 0.25);
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    final unit = widget.unit;
    final size = unit * 8;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(
          dimension: size,
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, _) => CustomPaint(
              painter: _HeartPainter(scale: _beat(_c.value), t: _c.value),
            ),
          ),
        ),
        Text(
          'Made with love',
          style: TextStyle(
            fontSize: unit * 0.85,
            fontWeight: FontWeight.w600,
            color: _Palette.textSoft,
          ),
        ),
      ],
    );
  }
}

class _HeartPainter extends CustomPainter {
  final double scale;
  final double t; // 0..1 per beat, drives the sparkle twinkle
  _HeartPainter({required this.scale, required this.t});

  static const _pink = Color(0xFFFF8FA3);
  static const _red = Color(0xFFE53950);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Sparkles, each twinkling on its own phase.
    const spots = [
      (0.16, 0.22, 0.09, 0.0),
      (0.84, 0.16, 0.07, 0.33),
      (0.86, 0.70, 0.06, 0.66),
    ];
    for (final (x, y, r, phase) in spots) {
      final k = 0.5 + 0.5 * math.sin((t + phase) * 2 * math.pi);
      _sparkle(
        canvas,
        Offset(w * x, h * y),
        w * r * (0.4 + 0.6 * k),
        _Palette.gold.withValues(alpha: 0.3 + 0.7 * k),
      );
    }

    canvas.save();
    canvas.translate(w / 2, h * 0.55);
    canvas.scale(scale);
    final s = w * 0.36;
    final heart = Path()
      ..moveTo(0, s * 0.85)
      ..cubicTo(-s * 1.2, s * 0.05, -s * 0.95, -s * 0.95, 0, -s * 0.38)
      ..cubicTo(s * 0.95, -s * 0.95, s * 1.2, s * 0.05, 0, s * 0.85)
      ..close();
    canvas.drawPath(
      heart,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_pink, _red],
        ).createShader(Rect.fromLTRB(-s, -s, s, s)),
    );
    // Shine
    canvas.drawArc(
      Rect.fromCircle(center: Offset(-s * 0.42, -s * 0.28), radius: s * 0.28),
      math.pi * 1.05,
      math.pi * 0.5,
      false,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.09
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  void _sparkle(Canvas canvas, Offset c, double r, Color color) {
    final path = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_HeartPainter old) => old.scale != scale || old.t != t;
}

class _UpiQrCard extends StatelessWidget {
  final Uint8List qr;
  final String caption;
  final double unit;

  const _UpiQrCard({
    super.key,
    required this.qr,
    required this.caption,
    required this.unit,
  });

  @override
  Widget build(BuildContext context) {
    return _Card(
      padding: EdgeInsets.all(unit * 0.6),
      child: Column(
        children: [
          Expanded(
            child: AspectRatio(
              aspectRatio: 1,
              child: Image.memory(qr, fit: BoxFit.contain),
            ),
          ),
          SizedBox(height: unit * 0.3),
          if (caption.isNotEmpty)
            Text(
              caption,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: unit * 0.95,
                fontWeight: FontWeight.w800,
                color: _Palette.primary,
              ),
            ),
          Text(
            'Any UPI app',
            style: TextStyle(fontSize: unit * 0.7, color: _Palette.textSoft),
          ),
        ],
      ),
    );
  }
}

class _TotalsCard extends StatelessWidget {
  final List<CustomerDisplayTotal> totals;
  final double unit;

  const _TotalsCard({required this.totals, required this.unit});

  @override
  Widget build(BuildContext context) {
    final rows = totals.where((t) => !t.isGrandTotal).toList();
    final grand = totals.where((t) => t.isGrandTotal).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rows.isNotEmpty)
          _Card(
            padding: EdgeInsets.symmetric(
              horizontal: unit * 0.6,
              vertical: unit * 0.4,
            ),
            child: Column(
              children: [
                for (final t in rows)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: unit * 0.18),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            t.label,
                            style: TextStyle(
                              fontSize: unit * 0.85,
                              color: _Palette.textSoft,
                            ),
                          ),
                        ),
                        Text(
                          t.value,
                          style: TextStyle(
                            fontSize: unit * 0.85,
                            fontWeight: FontWeight.w600,
                            color: _Palette.text,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        for (final t in grand)
          Container(
            margin: EdgeInsets.only(top: unit * 0.5),
            padding: EdgeInsets.symmetric(
              horizontal: unit * 0.8,
              vertical: unit * 0.6,
            ),
            decoration: BoxDecoration(
              color: _Palette.primary,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    t.label,
                    style: TextStyle(
                      fontSize: unit * 1.3,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
                Text(
                  t.value,
                  style: TextStyle(
                    fontSize: unit * 1.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Slides a freshly added line in from the top with a short blue highlight.
class _NewLineEntrance extends StatefulWidget {
  final Widget child;
  final double unit;

  const _NewLineEntrance({super.key, required this.child, required this.unit});

  @override
  State<_NewLineEntrance> createState() => _NewLineEntranceState();
}

class _NewLineEntranceState extends State<_NewLineEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slide = CurvedAnimation(
      parent: _c,
      curve: const Interval(0, 0.3, curve: Curves.easeOutCubic),
    );
    final glow = CurvedAnimation(
      parent: _c,
      curve: const Interval(0.3, 1, curve: Curves.easeOut),
    );
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) => Opacity(
        opacity: slide.value,
        child: Transform.translate(
          offset: Offset(0, -widget.unit * (1 - slide.value)),
          child: Container(
            color: _Palette.primary.withValues(alpha: 0.10 * (1 - glow.value)),
            child: child,
          ),
        ),
      ),
      child: widget.child,
    );
  }
}

class _LineRow extends StatelessWidget {
  final CustomerDisplayLine line;
  final double unit;

  const _LineRow({required this.line, required this.unit});

  @override
  Widget build(BuildContext context) {
    final main = TextStyle(
      fontSize: unit * 0.95,
      fontWeight: FontWeight.w600,
      color: _Palette.text,
    );
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: unit * 0.8,
        vertical: unit * 0.45,
      ),
      child: Row(
        children: [
          SizedBox(
            width: unit * 2.6,
            child: Text(
              '${line.quantity} ×',
              style: main.copyWith(color: _Palette.primary),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: main,
                ),
                if (line.detail.isNotEmpty)
                  Text(
                    line.detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: unit * 0.75,
                      color: _Palette.textSoft,
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(width: unit * 0.5),
          Text(line.amount, style: main),
        ],
      ),
    );
  }
}

// ── Paid: tick draws itself, confetti falls, thank-you ─────────────────────

class _PaidView extends StatefulWidget {
  final CustomerDisplaySnapshot snapshot;
  final double unit;

  const _PaidView({required this.snapshot, required this.unit});

  @override
  State<_PaidView> createState() => _PaidViewState();
}

class _PaidViewState extends State<_PaidView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final unit = widget.unit;
    final tick = CurvedAnimation(
      parent: _c,
      curve: const Interval(0, 0.35, curve: Curves.easeOut),
    );
    final text = CurvedAnimation(
      parent: _c,
      curve: const Interval(0.25, 0.55, curve: Curves.easeOut),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, _) => CustomPaint(painter: _ConfettiPainter(_c.value)),
          ),
        ),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedBuilder(
                animation: tick,
                builder: (_, _) => CustomPaint(
                  size: Size.square(unit * 5.5),
                  painter: _TickPainter(tick.value),
                ),
              ),
              SizedBox(height: unit),
              FadeTransition(
                opacity: text,
                child: Column(
                  children: [
                    Text(
                      'Thank you!',
                      style: TextStyle(
                        fontSize: unit * 2.4,
                        fontWeight: FontWeight.w800,
                        color: _Palette.text,
                      ),
                    ),
                    if (widget.snapshot.paidAmount.isNotEmpty) ...[
                      SizedBox(height: unit * 0.4),
                      Text(
                        'Paid ${widget.snapshot.paidAmount}',
                        style: TextStyle(
                          fontSize: unit * 1.4,
                          fontWeight: FontWeight.w700,
                          color: _Palette.primary,
                        ),
                      ),
                    ],
                    SizedBox(height: unit * 0.8),
                    Text(
                      'Please visit again',
                      style: TextStyle(
                        fontSize: unit * 1.0,
                        color: _Palette.textSoft,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TickPainter extends CustomPainter {
  final double progress; // 0..1
  _TickPainter(this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = s * 0.07;
    final pen = Paint()
      ..color = _Palette.success
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    final rect = Rect.fromLTWH(stroke, stroke, s - stroke * 2, s - stroke * 2);
    // Ring draws in the first 60%, the tick in the rest.
    final ringT = (progress / 0.6).clamp(0.0, 1.0);
    canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * ringT, false, pen);

    final tickT = ((progress - 0.6) / 0.4).clamp(0.0, 1.0);
    if (tickT <= 0) return;
    final p1 = Offset(s * 0.30, s * 0.52);
    final p2 = Offset(s * 0.45, s * 0.66);
    final p3 = Offset(s * 0.72, s * 0.38);
    final path = Path()..moveTo(p1.dx, p1.dy);
    final firstLeg = (tickT / 0.4).clamp(0.0, 1.0);
    path.lineTo(
      p1.dx + (p2.dx - p1.dx) * firstLeg,
      p1.dy + (p2.dy - p1.dy) * firstLeg,
    );
    if (tickT > 0.4) {
      final secondLeg = ((tickT - 0.4) / 0.6).clamp(0.0, 1.0);
      path.lineTo(
        p2.dx + (p3.dx - p2.dx) * secondLeg,
        p2.dy + (p3.dy - p2.dy) * secondLeg,
      );
    }
    canvas.drawPath(path, pen);
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.progress != progress;
}

class _ConfettiPainter extends CustomPainter {
  final double t; // 0..1 over the paid animation
  _ConfettiPainter(this.t);

  static const _colors = [
    _Palette.primary,
    _Palette.gold,
    _Palette.success,
    Color(0xFF64B5F6),
  ];
  // Fixed seed: the same pieces every frame, so they fall smoothly.
  static final List<(double, double, double, double, int)> _pieces = () {
    final r = math.Random(7);
    return List.generate(
      40,
      (i) => (
        r.nextDouble(), // x
        r.nextDouble() * 0.3, // start delay
        0.6 + r.nextDouble() * 0.6, // fall speed
        r.nextDouble() * math.pi, // spin phase
        i % _colors.length,
      ),
    );
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final piece = size.shortestSide * 0.018;
    for (final (x, delay, speed, phase, colorIndex) in _pieces) {
      final local = ((t - delay) / (1 - delay)).clamp(0.0, 1.0);
      if (local <= 0) continue;
      final y = -piece + (size.height + piece * 2) * local * speed;
      if (y > size.height + piece) continue;
      final fade = (1 - local).clamp(0.0, 1.0);
      final dx = math.sin(local * 6 + phase) * piece * 2;
      canvas.save();
      canvas.translate(size.width * x + dx, y);
      canvas.rotate(local * 8 + phase);
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: piece, height: piece * 0.5),
        Paint()..color = _colors[colorIndex].withValues(alpha: fade),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}
