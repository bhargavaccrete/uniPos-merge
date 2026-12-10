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
  static const Color navy = Color(0xFF0B2A5E);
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
              _PoweredByFooter(storeName: _storeName, unit: unit),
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

// ── Idle: host character, welcome and accepted payments ───────────────────

class _IdleView extends StatelessWidget {
  final CustomerDisplaySnapshot snapshot;
  final double unit;

  const _IdleView({required this.snapshot, required this.unit});

  @override
  Widget build(BuildContext context) {
    final name = snapshot.storeName.trim();
    final female = snapshot.character != 'arjun';
    final welcomeStyle = TextStyle(
      fontSize: unit * 2.3,
      fontWeight: FontWeight.w800,
      height: 1.15,
      color: _Palette.text,
    );
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _HostAvatar(
              female: female,
              mood: _Mood.idle,
              diameter: unit * 13,
            ),
            SizedBox(width: unit * 2.4),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: unit * 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text.rich(
                    TextSpan(
                      style: welcomeStyle,
                      children: name.isEmpty
                          ? const [TextSpan(text: 'Welcome!')]
                          : [
                              const TextSpan(text: 'Welcome to '),
                              TextSpan(
                                text: name,
                                style: const TextStyle(
                                  color: _Palette.primary,
                                ),
                              ),
                            ],
                    ),
                  ),
                  SizedBox(height: unit * 0.6),
                  Text(
                    'Your order will appear here as it is added.',
                    style: TextStyle(
                      fontSize: unit * 0.95,
                      height: 1.4,
                      color: _Palette.textSoft,
                    ),
                  ),
                  if (snapshot.showPayments &&
                      snapshot.paymentMethods.isNotEmpty) ...[
                    SizedBox(height: unit * 1.0),
                    Wrap(
                      spacing: unit * 0.5,
                      runSpacing: unit * 0.5,
                      children: [
                        // The shop's own enabled payment methods.
                        for (final p in snapshot.paymentMethods)
                          _PayChip(label: p, unit: unit),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PayChip extends StatelessWidget {
  final String label;
  final double unit;
  const _PayChip({required this.label, required this.unit});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: unit * 0.8, vertical: unit * 0.3),
      decoration: BoxDecoration(
        color: _Palette.card,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: _Palette.line),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: unit * 0.75,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF344054),
        ),
      ),
    );
  }
}

// ── Footer: store thank-you + company credit ──────────────────────────────

class _PoweredByFooter extends StatelessWidget {
  final String storeName;
  final double unit;

  const _PoweredByFooter({required this.storeName, required this.unit});

  @override
  Widget build(BuildContext context) {
    final soft = TextStyle(fontSize: unit * 0.7, color: _Palette.textSoft);
    final name = storeName.trim();
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: unit * 1.2, vertical: unit * 0.5),
      decoration: const BoxDecoration(
        color: _Palette.card,
        border: Border(top: BorderSide(color: _Palette.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              name.isEmpty
                  ? 'Thank you for visiting'
                  : 'Thank you for choosing $name',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: soft,
            ),
          ),
          Text('Powered by ', style: soft),
          SizedBox(width: unit * 0.4),
          // The company logo already carries the "Accrete" name.
          Image.asset(
            'assets/images/accrete_logo.png',
            height: unit * 1.7,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
            semanticLabel: 'Accrete',
          ),
        ],
      ),
    );
  }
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
                        : _HostCard(
                            key: const ValueKey('host'),
                            female: snapshot.character != 'arjun',
                            lineCount: lines.length,
                            unit: unit,
                          ),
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

/// Fills the space above the totals: the host reacts to the order with a short
/// line that changes every time an item is added.
class _HostCard extends StatelessWidget {
  final bool female;
  final int lineCount;
  final double unit;

  const _HostCard({
    super.key,
    required this.female,
    required this.lineCount,
    required this.unit,
  });

  static const _lines = [
    ('Great choice!', 'Added to your order'),
    ('Nice pick!', 'Freshly made for you'),
    ('Good one!', 'Anything else today?'),
    ('Lovely!', 'We will have it ready soon'),
  ];

  @override
  Widget build(BuildContext context) {
    final msg = _lines[(lineCount - 1).clamp(0, 1 << 20) % _lines.length];
    return _Card(
      padding: EdgeInsets.all(unit * 0.7),
      child: Row(
        children: [
          _HostAvatar(female: female, mood: _Mood.cart, diameter: unit * 6.2),
          SizedBox(width: unit * 0.7),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(-0.06, 0),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              ),
              child: Container(
                key: ValueKey(lineCount),
                width: double.infinity,
                padding: EdgeInsets.symmetric(
                  horizontal: unit * 0.7,
                  vertical: unit * 0.55,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF4FF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      msg.$1,
                      style: TextStyle(
                        fontSize: unit * 0.95,
                        fontWeight: FontWeight.w700,
                        color: _Palette.navy,
                      ),
                    ),
                    Text(
                      msg.$2,
                      style: TextStyle(
                        fontSize: unit * 0.7,
                        color: _Palette.textSoft,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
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
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _HostAvatar(
                  female: widget.snapshot.character != 'arjun',
                  mood: _Mood.paid,
                  diameter: unit * 12,
                ),
                SizedBox(width: unit * 2.2),
                FadeTransition(
                  opacity: text,
                  child: _Card(
                    padding: EdgeInsets.symmetric(
                      horizontal: unit * 1.6,
                      vertical: unit * 1.2,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: unit * 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedBuilder(
                                animation: tick,
                                builder: (_, _) => CustomPaint(
                                  size: Size.square(unit * 2.4),
                                  painter: _TickPainter(tick.value),
                                ),
                              ),
                              SizedBox(width: unit * 0.6),
                              Text(
                                'Payment received',
                                style: TextStyle(
                                  fontSize: unit * 1.4,
                                  fontWeight: FontWeight.w800,
                                  color: _Palette.success,
                                ),
                              ),
                            ],
                          ),
                          if (widget.snapshot.paidAmount.isNotEmpty) ...[
                            SizedBox(height: unit * 0.5),
                            Text(
                              widget.snapshot.paidAmount,
                              style: TextStyle(
                                fontSize: unit * 3.2,
                                fontWeight: FontWeight.w800,
                                color: _Palette.primary,
                              ),
                            ),
                          ],
                          SizedBox(height: unit * 0.5),
                          Text(
                            'Thank you, please visit again',
                            style: TextStyle(
                              fontSize: unit * 0.95,
                              color: _Palette.textSoft,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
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


// ── Host character (Ava / Arjun) ───────────────────────────────────────────

enum _Mood { idle, cart, paid }

/// Round avatar: a tinted disc with the host drawn from the chest up.
class _HostAvatar extends StatelessWidget {
  final bool female;
  final _Mood mood;
  final double diameter;

  const _HostAvatar({
    required this.female,
    required this.mood,
    required this.diameter,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: diameter,
      height: diameter,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFFE3EBF8),
        border: Border.all(color: Colors.white, width: diameter * 0.025),
        boxShadow: [
          BoxShadow(
            color: _Palette.primary.withValues(alpha: 0.12),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: diameter * 1.12,
            child: _HostCharacter(female: female, mood: mood),
          ),
        ],
      ),
    );
  }
}

/// Animated host. The mood decides what the character does:
/// idle waves, cart nods and glances at the order, paid cheers and jumps.
class _HostCharacter extends StatefulWidget {
  final bool female;
  final _Mood mood;

  const _HostCharacter({required this.female, required this.mood});

  @override
  State<_HostCharacter> createState() => _HostCharacterState();
}

class _HostCharacterState extends State<_HostCharacter>
    with TickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4600),
  )..repeat();
  // One-shot: arms ease into the pose, and the paid mood jumps twice.
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  )..forward();

  @override
  void dispose() {
    _loop.dispose();
    _enter.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_HostCharacter old) {
    super.didUpdateWidget(old);
    if (old.mood != widget.mood) _enter.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: Listenable.merge([_loop, _enter]),
        builder: (_, _) => CustomPaint(
          painter: _HostPainter(
            female: widget.female,
            mood: widget.mood,
            t: _loop.value,
            enter: _enter.value,
          ),
        ),
      ),
    );
  }
}

/// Draws the host in a 200 x 224 design space. Shapes are written as small
/// SVG-style paths (M / L / Q / Z only) so they stay easy to tweak.
class _HostPainter extends CustomPainter {
  final bool female;
  final _Mood mood;
  final double t; // 0..1, loops
  final double enter; // 0..1, one-shot

  _HostPainter({
    required this.female,
    required this.mood,
    required this.t,
    required this.enter,
  });

  static const _navy = Color(0xFF0B2A5E);
  static const _navyDark = Color(0xFF08306A);
  static const _blue = Color(0xFF1556B8);
  static const _gold = Color(0xFFF2B93B);
  static const _ink = Color(0xFF1B120F);

  Color get _skin => female ? const Color(0xFFF4CDAF) : const Color(0xFFF2C9A5);
  Color get _shade =>
      female ? const Color(0xFFE3B08B) : const Color(0xFFE6B58C);
  Color get _hair => female ? const Color(0xFF2E1F1A) : const Color(0xFF3A2A22);

  static double _rad(double deg) => deg * math.pi / 180;

  static final Map<String, Path> _paths = {};
  static Path _p(String d) => _paths.putIfAbsent(d, () => _parse(d));

  static Path _parse(String d) {
    final path = Path();
    final tokens = RegExp(r'[MLQZ]|-?\d+\.?\d*')
        .allMatches(d)
        .map((m) => m[0]!)
        .toList();
    var i = 0;
    var cmd = 'M';
    double n() => double.parse(tokens[i++]);
    while (i < tokens.length) {
      if (RegExp(r'[MLQZ]').hasMatch(tokens[i])) {
        cmd = tokens[i++];
        if (cmd == 'Z') {
          path.close();
          continue;
        }
      }
      switch (cmd) {
        case 'M':
          path.moveTo(n(), n());
          cmd = 'L';
        case 'L':
          path.lineTo(n(), n());
        case 'Q':
          path.quadraticBezierTo(n(), n(), n(), n());
      }
    }
    return path;
  }

  void _fill(Canvas c, String d, Color color) =>
      c.drawPath(_p(d), Paint()..color = color);

  void _line(Canvas c, String d, Color color, double w) => c.drawPath(
        _p(d),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..strokeCap = StrokeCap.round,
      );

  void _arm(
    Canvas c,
    Offset shoulder,
    Offset tip,
    double angle, {
    bool open = false,
  }) {
    c.save();
    c.translate(shoulder.dx, shoulder.dy);
    c.rotate(angle);
    c.drawLine(
      Offset.zero,
      tip,
      Paint()
        ..color = _navy
        ..strokeWidth = 19
        ..strokeCap = StrokeCap.round,
    );
    final dir = tip / tip.distance;
    final side = Offset(-dir.dy, dir.dx);
    final hand = tip + dir * 4.5;
    final skin = Paint()..color = _skin;
    if (open) {
      // Raised hand: palm plus four fingers and a thumb, so it reads as a wave.
      final finger = Paint()
        ..color = _skin
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.4
        ..strokeCap = StrokeCap.round;
      // Four fingers fanned out from the palm; middle two are the longest.
      const fan = [-26.0, -9.0, 9.0, 26.0];
      const reach = [12.0, 15.0, 15.0, 12.0];
      for (var i = 0; i < 4; i++) {
        final a = fan[i] * math.pi / 180;
        final d = Offset(
          dir.dx * math.cos(a) - dir.dy * math.sin(a),
          dir.dx * math.sin(a) + dir.dy * math.cos(a),
        );
        c.drawLine(hand + dir * 3, hand + dir * 3 + d * reach[i], finger);
      }
      // Thumb on the side facing the body.
      final inner = tip.dx > 0 ? -side : side;
      c.drawLine(hand + inner * 5, hand + inner * 12 + dir * 6, finger);
    }
    c.drawCircle(hand, open ? 8.5 : 7.5, skin);
    c.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 200);

    final bob = math.sin(t * 2 * math.pi) * 1.5;
    final jump = mood == _Mood.paid && enter < 1
        ? math.max(0.0, math.sin(enter * 4 * math.pi)) * 12
        : 0.0;
    canvas.translate(0, bob - jump);

    final ease = Curves.easeOutBack.transform((enter * 3).clamp(0.0, 1.0));
    final double rightArm;
    final double leftArm;
    switch (mood) {
      case _Mood.idle:
        // Welcome: hands stay at rest (see the draw switch below).
        rightArm = 0;
        leftArm = 0;
      case _Mood.cart:
        rightArm = _rad(-4) * ease;
        leftArm = 0;
      case _Mood.paid:
        // Mirror images: both forearms point the same angle off vertical.
        rightArm = _rad(-150) * ease;
        leftArm = _rad(150) * ease;
    }

    if (female) {
      _fill(
        canvas,
        'M62 102 Q52 56 100 53 Q148 56 138 102 L144 176 Q140 200 122 194 '
        'L78 194 Q60 200 56 176 Z',
        _hair,
      );
    }

    // Torso
    _fill(canvas, 'M34 232 Q36 166 74 158 L126 158 Q164 166 166 232 Z', _navy);
    if (female) {
      _fill(canvas, 'M82 158 L100 190 L118 158 Z', Colors.white);
      _fill(canvas, 'M74 158 L90 158 L102 196 L84 200 Z', _navyDark);
      _fill(canvas, 'M126 158 L110 158 L98 196 L116 200 Z', _navyDark);
      _line(canvas, 'M86 162 Q100 180 114 162', _gold, 1.8);
      canvas.drawCircle(const Offset(100, 176), 2.4, Paint()..color = _gold);
    } else {
      // Same shade as the neck, so raised palms stay distinct from the chest.
      _fill(canvas, 'M84 156 L100 178 L116 156 Z', _shade);
      _fill(canvas, 'M78 156 L96 180 L88 182 L68 162 Z', _blue);
      _fill(canvas, 'M122 156 L104 180 L112 182 L132 162 Z', _blue);
    }
    // Name badge
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(128, 188, 24, 12),
        const Radius.circular(3),
      ),
      Paint()..color = Colors.white,
    );
    canvas.drawRect(
      const Rect.fromLTWH(132, 192, 12, 2),
      Paint()..color = _blue,
    );
    canvas.drawRect(
      const Rect.fromLTWH(132, 196, 16, 2),
      Paint()..color = const Color(0xFF98A2B3),
    );

    if (female) {
      _fill(canvas, 'M68 108 Q54 138 58 176 Q68 182 74 170 Q72 142 78 118 Z',
          _hair);
      _fill(canvas, 'M132 108 Q146 138 142 176 Q132 182 126 170 Q128 142 122 118 Z',
          _hair);
    }

    _head(canvas);

    switch (mood) {
      case _Mood.idle:
      case _Mood.cart:
        // Relaxed: both hands rest in front of the body, fully in the circle.
        _restingHands(canvas);
      case _Mood.paid:
        // Both raised arms are drawn in front of the body, so they match.
        _arm(canvas, const Offset(46, 174), const Offset(-9, 19), leftArm,
            open: true);
        _arm(canvas, const Offset(154, 174), const Offset(9, 19), rightArm,
            open: true);
    }
    canvas.restore();
  }

  /// Relaxed pose: forearms come in at the waist with fingers pointing toward
  /// the centre. [leftOnly] draws just the left hand (the right arm is then
  /// busy doing something else).
  void _restingHands(Canvas c, {bool leftOnly = false}) {
    final sleeve = Paint()
      ..color = const Color(0xFF14397A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 19
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final skin = Paint()..color = _skin;
    for (final mirror in leftOnly ? const [false] : const [false, true]) {
      Offset pt(double x, double y) => Offset(mirror ? 200 - x : x, y);
      final shoulder = pt(46, 174);
      final elbow = pt(46, 196);
      final hand = pt(80, 200);
      c.drawPath(
        Path()
          ..moveTo(shoulder.dx, shoulder.dy)
          ..lineTo(elbow.dx, elbow.dy)
          ..lineTo(hand.dx, hand.dy),
        sleeve,
      );
      final dir = (hand - elbow) / (hand - elbow).distance;
      final side = Offset(-dir.dy, dir.dx);
      final finger = Paint()
        ..color = _skin
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.6
        ..strokeCap = StrokeCap.round;
      for (var i = -1; i <= 2; i++) {
        final base = hand + side * ((i - 0.5) * 4.2);
        c.drawLine(base + dir * 3, base + dir * 11.5, finger);
      }
      // Thumb on top of the hand, pointing toward the centre.
      const up = Offset(0, -1);
      c.drawLine(
        hand + up * 5,
        hand + up * 8 + dir * 9,
        Paint()
          ..color = _skin
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.4
          ..strokeCap = StrokeCap.round,
      );
      c.drawCircle(hand, 7.5, skin);
    }
  }

  void _head(Canvas canvas) {
    final nod = switch (mood) {
      // Gentle tilt toward the welcome text.
      _Mood.idle => _rad(-2.5) * math.sin(t * 2 * math.pi),
      _Mood.cart => _rad(3) * (0.5 + 0.5 * math.sin(t * 2 * math.pi * 2)),
      _Mood.paid => 0.0,
    };
    canvas.save();
    canvas.translate(100, 140);
    canvas.rotate(nod);
    canvas.translate(-100, -140);

    // Neck, ears, face
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(93, 126, 14, 34),
        const Radius.circular(7),
      ),
      Paint()..color = _shade,
    );
    for (final x in const [71.0, 129.0]) {
      canvas.drawCircle(Offset(x, 108), 5.5, Paint()..color = _shade);
    }
    if (female) {
      for (final x in const [70.0, 130.0]) {
        canvas.drawCircle(Offset(x, 115), 2.6, Paint()..color = _gold);
      }
    }
    _fill(
      canvas,
      'M71 100 Q71 68 100 68 Q129 68 129 100 Q129 134 100 139 Q71 134 71 100 Z',
      _skin,
    );

    // Hair on top
    if (female) {
      _fill(
        canvas,
        'M68 110 Q56 60 100 55 Q144 60 132 110 Q130 90 120 80 Q104 74 90 84 '
        'Q78 94 68 110 Z',
        _hair,
      );
      _line(canvas, 'M84 65 Q100 59 118 67',
          Colors.white.withValues(alpha: 0.18), 3);
    } else {
      _fill(
        canvas,
        'M68 104 Q60 56 102 58 Q144 58 132 104 Q128 86 114 80 Q96 90 76 82 '
        'Q70 90 68 104 Z',
        _hair,
      );
      _line(canvas, 'M70 92 Q66 70 82 62', _hair, 8);
    }

    // Brows
    _line(canvas, 'M80 94 Q88 88 96 92 M104 92 Q112 88 120 94', _hair,
        female ? 2.4 : 3.4);

    // Eyes
    final happy = mood == _Mood.paid;
    if (happy) {
      _line(canvas, 'M82 106 Q88 98 94 106 M106 106 Q112 98 118 106', _ink,
          3.2);
      if (female) {
        _line(canvas, 'M82 106 L79.5 103 M118 106 L120.5 103', _ink, 2);
      }
    } else {
      final blink = (t > 0.94 && t < 0.98) ? 0.1 : 1.0;
      final glance =
          mood == _Mood.cart ? const Offset(-2, 1) : Offset.zero;
      for (final side in const [-1.0, 1.0]) {
        canvas.save();
        canvas.translate(100 + side * 12, 104);
        canvas.scale(1, blink);
        canvas.drawOval(
          Rect.fromCenter(center: glance, width: 8.4, height: 10),
          Paint()..color = const Color(0xFF2B1B17),
        );
        canvas.drawCircle(
          glance + const Offset(1.6, -1.6),
          1.4,
          Paint()..color = Colors.white,
        );
        if (female) {
          canvas.drawPath(
            Path()
              ..moveTo(-6, -1)
              ..quadraticBezierTo(0, -6.5, 6, -1)
              ..moveTo(side * 6, -1)
              ..lineTo(side * 9, -4),
            Paint()
              ..color = _ink
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.1
              ..strokeCap = StrokeCap.round,
          );
        }
        canvas.restore();
      }
    }

    // Nose, cheeks
    _line(canvas, 'M99 112 Q100 116 102.5 116', _shade, 1.8);
    for (final x in const [79.0, 121.0]) {
      canvas.drawCircle(
        Offset(x, 117),
        5.5,
        Paint()
          ..color = const Color(0xFFF29C9C)
              .withValues(alpha: female ? 0.3 : 0.15),
      );
    }

    // Mouth
    if (happy) {
      _fill(canvas, 'M87 121 Q100 143 113 121 Z', const Color(0xFF8A2E3E));
      _fill(canvas, 'M90 122 Q100 127 110 122 L109 125 Q100 130 91 125 Z',
          Colors.white);
    } else if (female) {
      _fill(canvas, 'M90 123 Q100 129 110 123 Q100 135 90 123 Z',
          const Color(0xFFD9506A));
    } else {
      _line(canvas, 'M89 122 Q100 132 111 122', const Color(0xFF8A3B2E), 3);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HostPainter old) =>
      old.t != t ||
      old.enter != enter ||
      old.mood != mood ||
      old.female != female;
}