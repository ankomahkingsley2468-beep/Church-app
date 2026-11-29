import 'dart:io';

import 'package:flutter/material.dart';

import 'util.dart';

const kNavy = Color(0xFF1E3A8A);
const kNavyDark = Color(0xFF14275E);
const kBlue = Color(0xFF3B5BDB);
const kGold = Color(0xFFF5B301);
const kBg = Color(0xFFF4F6FB);
const kGreen = Color(0xFF16A34A);
const kRed = Color(0xFFDC2626);
const kAmber = Color(0xFFD97706);
const kMuted = Color(0xFF6B7280);

const kGradient = LinearGradient(
  colors: [kNavyDark, kNavy, kBlue],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

const _shadow = [
  BoxShadow(color: Color(0x14000000), blurRadius: 10, offset: Offset(0, 3)),
];

final ButtonStyle bigButton = FilledButton.styleFrom(
  minimumSize: const Size.fromHeight(50),
  backgroundColor: kNavy,
  foregroundColor: Colors.white,
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
);

InputDecoration deco(String label, {IconData? icon, String? hint}) {
  OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c, width: w),
      );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    prefixIcon: icon == null ? null : Icon(icon, color: kMuted),
    filled: true,
    fillColor: Colors.white,
    border: b(const Color(0xFFD9DEEA)),
    enabledBorder: b(const Color(0xFFD9DEEA)),
    focusedBorder: b(kNavy, 2),
  );
}

InputDecoration searchDeco(String hint) {
  return InputDecoration(
    hintText: hint,
    prefixIcon: const Icon(Icons.search, color: kMuted),
    filled: true,
    fillColor: Colors.white,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(vertical: 12),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(28),
      borderSide: BorderSide.none,
    ),
  );
}

Widget avatar(String? photo, String name, {double r = 22}) {
  final has = photo != null && photo.isNotEmpty && File(photo).existsSync();
  return CircleAvatar(
    radius: r,
    backgroundColor: const Color(0xFFE0E7FF),
    foregroundColor: kNavy,
    backgroundImage: has ? FileImage(File(photo)) : null,
    child: has
        ? null
        : Text(
            name.isEmpty ? '?' : name[0].toUpperCase(),
            style: TextStyle(fontSize: r * 0.85, fontWeight: FontWeight.w700),
          ),
  );
}

Future<bool> confirm(BuildContext context, String title, String message,
    {String action = 'Delete'}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel')),
        TextButton(
            onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
      ],
    ),
  );
  return ok == true;
}

class GradientHeader extends StatelessWidget {
  final Widget child;
  final double bottomPadding;
  const GradientHeader({super.key, required this.child, this.bottomPadding = 20});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: kGradient,
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(28),
          bottomRight: Radius.circular(28),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, bottomPadding),
          child: child,
        ),
      ),
    );
  }
}

class AppCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  const AppCard(
      {super.key,
      required this.child,
      this.onTap,
      this.padding = const EdgeInsets.all(14)});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: _shadow,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;
  const StatCard(
      {super.key,
      required this.icon,
      required this.label,
      required this.value,
      required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: _shadow,
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withAlpha(32),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value,
                      style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF111827))),
                ),
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: kMuted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  const EmptyState(
      {super.key,
      required this.icon,
      required this.title,
      required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: const BoxDecoration(
                  color: Color(0xFFE0E7FF), shape: BoxShape.circle),
              child: Icon(icon, size: 40, color: kNavy),
            ),
            const SizedBox(height: 16),
            Text(title,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(color: kMuted)),
          ],
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  const SectionTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
      child: Text(text,
          style: const TextStyle(
              fontSize: 15, fontWeight: FontWeight.w700, color: kNavy)),
    );
  }
}

// ------------------------------------------------------------ Backgrounds

/// Soft church-themed background: gentle gradient with faint crosses.
class AppBackground extends StatelessWidget {
  const AppBackground({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFE6EDFF), Color(0xFFF6F8FD), Color(0xFFFFF6E3)],
        ),
      ),
      child: CustomPaint(
        painter: _PatternPainter(dark: false),
        size: Size.infinite,
      ),
    );
  }
}

/// Puts the soft background behind a screen's content.
Widget withBg(Widget child) {
  return Stack(
    fit: StackFit.expand,
    children: [
      const Positioned.fill(child: AppBackground()),
      child,
    ],
  );
}

class _PatternPainter extends CustomPainter {
  final bool dark;
  const _PatternPainter({required this.dark});

  static const _spots = [
    [0.12, 0.20, 46.0],
    [0.86, 0.14, 34.0],
    [0.70, 0.40, 62.0],
    [0.18, 0.58, 38.0],
    [0.90, 0.68, 44.0],
    [0.46, 0.84, 54.0],
    [0.10, 0.94, 32.0],
    [0.80, 0.95, 36.0],
  ];

  void _cross(Canvas canvas, Offset c, double s, Paint paint) {
    final w = s * 0.28;
    final r = Radius.circular(w * 0.3);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(c.dx - w / 2, c.dy - s / 2, w, s), r),
        paint);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(c.dx - s * 0.35, c.dy - s / 2 + s * 0.26, s * 0.7, w),
            r),
        paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final crossPaint = Paint()
      ..color = dark ? Colors.white.withAlpha(20) : kNavy.withAlpha(16);
    final ringPaint = Paint()
      ..color = dark ? kGold.withAlpha(30) : kGold.withAlpha(34)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final s in _spots) {
      _cross(canvas, Offset(size.width * s[0], size.height * s[1]), s[2],
          crossPaint);
    }
    canvas.drawCircle(Offset(size.width * 0.92, size.height * 0.05),
        size.width * 0.28, ringPaint);
    canvas.drawCircle(Offset(size.width * 0.05, size.height * 0.78),
        size.width * 0.22, ringPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ------------------------------------------------------------- Auth screens

class AuthShell extends StatelessWidget {
  final Widget child;
  final String? heading;
  const AuthShell({super.key, required this.child, this.heading});

  @override
  Widget build(BuildContext context) {
    final verse = verseOfDay();
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: DecoratedBox(decoration: BoxDecoration(gradient: kGradient)),
          ),
          const Positioned.fill(
            child: CustomPaint(painter: _PatternPainter(dark: true)),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 92,
                        height: 92,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: kGold, width: 3),
                        ),
                        child: const Icon(Icons.church, size: 50, color: kNavy),
                      ),
                      const SizedBox(height: 16),
                      if (heading != null)
                        Text(heading!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 24,
                                fontWeight: FontWeight.w800)),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(22),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: const [
                            BoxShadow(
                                color: Color(0x33000000),
                                blurRadius: 24,
                                offset: Offset(0, 10)),
                          ],
                        ),
                        child: child,
                      ),
                      const SizedBox(height: 22),
                      Text('\u201C${verse[0]}\u201D',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                              fontStyle: FontStyle.italic,
                              height: 1.4)),
                      const SizedBox(height: 4),
                      Text('\u2014 ${verse[1]}',
                          style: const TextStyle(
                              color: kGold,
                              fontSize: 12,
                              fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class RoleBadge extends StatelessWidget {
  final String label;
  const RoleBadge(this.label, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(40),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(label,
          style: const TextStyle(
              color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
    );
  }
}
