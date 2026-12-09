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
  static const Color primarySoft = Color(0xFFDFE9FB);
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

  CustomerDisplaySnapshot _snapshot =
      const CustomerDisplaySnapshot(mode: CustomerDisplayMode.idle);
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
      body: LayoutBuilder(builder: (context, c) {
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
                child: KeyedSubtree(key: ValueKey(_snapshot.mode), child: body),
              ),
            ),
          ],
        );
      }),
    );
  }
}

// ── Brand bar ──────────────────────────────────────────────────────────────

class _BrandBar extends StatelessWidget {
  final Uint8List? logo;
  final String storeName;
  final double unit;

  const _BrandBar(
      {required this.logo, required this.storeName, required this.unit});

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

// ── Idle: floating serving dome + welcome ──────────────────────────────────

class _IdleView extends StatelessWidget {
  final CustomerDisplaySnapshot snapshot;
  final double unit;

  const _IdleView({required this.snapshot, required this.unit});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _FloatingDome(width: unit * 11),
          SizedBox(height: unit * 0.8),
          Text(
            'Welcome!',
            style: TextStyle(
              fontSize: unit * 2.2,
              fontWeight: FontWeight.w800,
              color: _Palette.text,
            ),
          ),
          SizedBox(height: unit * 0.3),
          Text(
            'Your order details will appear here',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: unit * 0.95,
              color: _Palette.textSoft,
            ),
          ),
        ],
      ),
    );
  }
}

/// Serving dome (cloche) that bobs gently up and down.
class _FloatingDome extends StatefulWidget {
  final double width;
  const _FloatingDome({required this.width});

  @override
  State<_FloatingDome> createState() => _FloatingDomeState();
}

class _FloatingDomeState extends State<_FloatingDome>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.width;
    final h = w * 0.6;
    return SizedBox(
      width: w,
      height: h,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) {
          final t = Curves.easeInOut.transform(_c.value);
          return CustomPaint(painter: _DomePainter(lift: t));
        },
      ),
    );
  }
}

class _DomePainter extends CustomPainter {
  final double lift; // 0..1
  _DomePainter({required this.lift});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final dy = -h * 0.06 * lift;

    // Shadow shrinks as the dome rises.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w / 2, h * 0.92),
        width: w * (0.70 - 0.08 * lift),
        height: h * 0.10,
      ),
      Paint()..color = _Palette.primary.withValues(alpha: 0.10),
    );

    canvas.save();
    canvas.translate(0, dy);
    // Tray
    final tray = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.12, h * 0.66, w * 0.76, h * 0.09),
      Radius.circular(h * 0.045),
    );
    canvas.drawRRect(tray, Paint()..color = _Palette.primary);
    // Dome
    final dome = Path()
      ..moveTo(w * 0.18, h * 0.66)
      ..arcToPoint(Offset(w * 0.82, h * 0.66),
          radius: Radius.elliptical(w * 0.32, h * 0.5));
    canvas.drawPath(dome, Paint()..color = _Palette.primarySoft);
    // Highlight
    final highlight = Path()
      ..moveTo(w * 0.27, h * 0.62)
      ..arcToPoint(Offset(w * 0.45, h * 0.30),
          radius: Radius.elliptical(w * 0.25, h * 0.4));
    canvas.drawPath(
      highlight,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = h * 0.035
        ..strokeCap = StrokeCap.round,
    );
    // Knob
    canvas.drawCircle(
        Offset(w / 2, h * 0.14), h * 0.055, Paint()..color = _Palette.primary);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DomePainter old) => old.lift != lift;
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
                        horizontal: unit * 0.8, vertical: unit * 0.6),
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
                        : const SizedBox.shrink(key: ValueKey('none')),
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

class _UpiQrCard extends StatelessWidget {
  final Uint8List qr;
  final String caption;
  final double unit;

  const _UpiQrCard(
      {super.key, required this.qr, required this.caption, required this.unit});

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
                horizontal: unit * 0.6, vertical: unit * 0.4),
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
                horizontal: unit * 0.8, vertical: unit * 0.6),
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
        parent: _c, curve: const Interval(0, 0.3, curve: Curves.easeOutCubic));
    final glow = CurvedAnimation(
        parent: _c, curve: const Interval(0.3, 1, curve: Curves.easeOut));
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
      padding:
          EdgeInsets.symmetric(horizontal: unit * 0.8, vertical: unit * 0.45),
      child: Row(
        children: [
          SizedBox(
            width: unit * 2.6,
            child: Text('${line.quantity} ×',
                style: main.copyWith(color: _Palette.primary)),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(line.name,
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: main),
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
        parent: _c, curve: const Interval(0, 0.35, curve: Curves.easeOut));
    final text = CurvedAnimation(
        parent: _c, curve: const Interval(0.25, 0.55, curve: Curves.easeOut));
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
    path.lineTo(p1.dx + (p2.dx - p1.dx) * firstLeg,
        p1.dy + (p2.dy - p1.dy) * firstLeg);
    if (tickT > 0.4) {
      final secondLeg = ((tickT - 0.4) / 0.6).clamp(0.0, 1.0);
      path.lineTo(p2.dx + (p3.dx - p2.dx) * secondLeg,
          p2.dy + (p3.dy - p2.dy) * secondLeg);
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
