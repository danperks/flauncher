/*
 * FLauncher
 * Copyright (C) 2021  Étienne Fesser
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */

import 'dart:math' as math;

import 'package:flauncher/models/tv_program.dart';
import 'package:flutter/material.dart';

enum ServiceBrand {
  netflix,
  disneyPlus,
  youtube,
  spotify,
  stremio,
  itvx,
  bbcIplayer,
  primeVideo,
  channel4,
  generic,
}

/// Crisp, flat single-color monochrome vector brand mark for streaming services.
class ServiceBadgeIcon extends StatelessWidget {
  final String packageName;
  final double height;
  final Color color;

  const ServiceBadgeIcon({
    super.key,
    required this.packageName,
    this.height = 22,
    this.color = const Color(0xE6FFFFFF),
  });

  ServiceBrand get brand => brandForPackage(packageName);

  static ServiceBrand brandForPackage(String packageName) {
    final String lower = packageName.toLowerCase();
    if (packageName == TvProgram.netflixPackage || lower.contains("netflix")) {
      return ServiceBrand.netflix;
    }
    if (packageName == TvProgram.disneyPlusPackage || lower.contains("disney")) {
      return ServiceBrand.disneyPlus;
    }
    if (packageName == TvProgram.youtubePackage || lower.contains("youtube")) {
      return ServiceBrand.youtube;
    }
    if (packageName == TvProgram.spotifyPackage || lower.contains("spotify")) {
      return ServiceBrand.spotify;
    }
    if (packageName == TvProgram.stremioPackage || lower.contains("stremio")) {
      return ServiceBrand.stremio;
    }
    if (packageName == TvProgram.itvxPackage || lower.contains("itv")) {
      return ServiceBrand.itvx;
    }
    if (packageName == TvProgram.bbcIplayerPackage || lower.contains("iplayer")) {
      return ServiceBrand.bbcIplayer;
    }
    if (packageName == TvProgram.primeVideoPackage ||
        lower.contains("amazonvideo") ||
        lower.contains("primevideo")) {
      return ServiceBrand.primeVideo;
    }
    if (packageName == TvProgram.channel4Package || lower.contains("channel4")) {
      return ServiceBrand.channel4;
    }
    return ServiceBrand.generic;
  }

  static double _aspectRatioFor(ServiceBrand brand) {
    switch (brand) {
      case ServiceBrand.netflix:
        return 0.62;
      case ServiceBrand.disneyPlus:
        return 1.55;
      case ServiceBrand.youtube:
        return 1.42;
      case ServiceBrand.spotify:
        return 1.0;
      case ServiceBrand.stremio:
        return 1.0;
      case ServiceBrand.itvx:
        return 2.4;
      case ServiceBrand.bbcIplayer:
        return 1.1;
      case ServiceBrand.primeVideo:
        return 1.75;
      case ServiceBrand.channel4:
        return 0.85;
      case ServiceBrand.generic:
        return 1.25;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ServiceBrand resolved = brand;
    final double width = height * _aspectRatioFor(resolved);
    return Semantics(
      label: resolved.name,
      child: SizedBox(
        width: width,
        height: height,
        child: CustomPaint(
          painter: _ServiceBrandPainter(brand: resolved, color: color),
        ),
      ),
    );
  }
}

class _ServiceBrandPainter extends CustomPainter {
  final ServiceBrand brand;
  final Color color;

  const _ServiceBrandPainter({required this.brand, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    switch (brand) {
      case ServiceBrand.netflix:
        _paintNetflix(canvas, size);
      case ServiceBrand.disneyPlus:
        _paintDisneyPlus(canvas, size);
      case ServiceBrand.youtube:
        _paintYouTube(canvas, size);
      case ServiceBrand.spotify:
        _paintSpotify(canvas, size);
      case ServiceBrand.stremio:
        _paintStremio(canvas, size);
      case ServiceBrand.itvx:
        _paintItvx(canvas, size);
      case ServiceBrand.bbcIplayer:
        _paintBbcIplayer(canvas, size);
      case ServiceBrand.primeVideo:
        _paintPrimeVideo(canvas, size);
      case ServiceBrand.channel4:
        _paintChannel4(canvas, size);
      case ServiceBrand.generic:
        _paintGeneric(canvas, size);
    }
  }

  void _paintNetflix(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final double barW = w * 0.30;

    final Paint sidePaint = Paint()..color = color.withOpacity((color.opacity * 0.72).clamp(0.0, 1.0));
    final Paint ribbonPaint = Paint()..color = color;

    // Left vertical leg
    canvas.drawRect(Rect.fromLTWH(0, 0, barW, h), sidePaint);
    // Right vertical leg
    canvas.drawRect(Rect.fromLTWH(w - barW, 0, barW, h), sidePaint);
    // Diagonal ribbon across the front
    final Path ribbon = Path()
      ..moveTo(0, 0)
      ..lineTo(barW, 0)
      ..lineTo(w, h)
      ..lineTo(w - barW, h)
      ..close();
    canvas.drawPath(ribbon, ribbonPaint);
  }

  void _paintDisneyPlus(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;

    final Paint strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = h * 0.115
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Sweeping arc across top
    final Path arc = Path()
      ..moveTo(w * 0.08, h * 0.34)
      ..quadraticBezierTo(w * 0.46, -h * 0.08, w * 0.84, h * 0.30);
    canvas.drawPath(arc, strokePaint..strokeWidth = h * 0.085);

    // Bold geometric 'D'
    final Path dLetter = Path()
      ..moveTo(w * 0.14, h * 0.36)
      ..lineTo(w * 0.14, h * 0.90)
      ..lineTo(w * 0.34, h * 0.90)
      ..cubicTo(w * 0.56, h * 0.90, w * 0.56, h * 0.36, w * 0.34, h * 0.36)
      ..close();
    canvas.drawPath(dLetter, strokePaint..strokeWidth = h * 0.12);

    // Crisp '+'
    final double cx = w * 0.78;
    final double cy = h * 0.63;
    final double arm = h * 0.21;
    canvas.drawLine(Offset(cx - arm, cy), Offset(cx + arm, cy), strokePaint..strokeWidth = h * 0.12);
    canvas.drawLine(Offset(cx, cy - arm), Offset(cx, cy + arm), strokePaint..strokeWidth = h * 0.12);
  }

  void _paintYouTube(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;

    final RRect outer = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, h * 0.05, w, h * 0.90),
      Radius.circular(h * 0.24),
    );
    final Path combined = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(outer)
      ..addPolygon(
        [
          Offset(w * 0.40, h * 0.30),
          Offset(w * 0.40, h * 0.70),
          Offset(w * 0.68, h * 0.50),
        ],
        true,
      );
    canvas.drawPath(combined, Paint()..color = color);
  }

  void _paintSpotify(Canvas canvas, Size size) {
    final double r = math.min(size.width, size.height) / 2;
    final Offset center = Offset(size.width / 2, size.height / 2);

    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawCircle(center, r, Paint()..color = color);

    final Paint clearPaint = Paint()
      ..blendMode = BlendMode.clear
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // 3 curved soundwaves
    final List<(double yFrac, double halfWFrac, double liftFrac, double strokeFrac)> waves = [
      (0.36, 0.30, 0.10, 0.105),
      (0.53, 0.25, 0.08, 0.095),
      (0.69, 0.20, 0.06, 0.085),
    ];
    for (final wave in waves) {
      final double y = size.height * wave.$1;
      final double hw = size.width * wave.$2;
      final double lift = size.height * wave.$3;
      final Path p = Path()
        ..moveTo(center.dx - hw, y + lift * 0.15)
        ..quadraticBezierTo(center.dx + hw * 0.05, y - lift, center.dx + hw, y + lift * 0.45);
      canvas.drawPath(p, clearPaint..strokeWidth = size.height * wave.$4);
    }
    canvas.restore();
  }

  void _paintStremio(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final double cx = w / 2;
    final double cy = h / 2;
    final double rx = w * 0.48;
    final double ry = h * 0.48;
    final double cr = w * 0.09;

    // Rounded diamond silhouette
    final Path diamond = Path()
      ..moveTo(cx, cy - ry + cr)
      ..quadraticBezierTo(cx, cy - ry, cx + cr, cy - ry + cr)
      ..lineTo(cx + rx - cr, cy - cr)
      ..quadraticBezierTo(cx + rx, cy, cx + rx - cr, cy + cr)
      ..lineTo(cx + cr, cy + ry - cr)
      ..quadraticBezierTo(cx, cy + ry, cx - cr, cy + ry - cr)
      ..lineTo(cx - rx + cr, cy + cr)
      ..quadraticBezierTo(cx - rx, cy, cx - rx + cr, cy - cr)
      ..close();

    // Cut out centered play triangle
    final Path combined = Path()
      ..fillType = PathFillType.evenOdd
      ..addPath(diamond, Offset.zero)
      ..addPolygon(
        [
          Offset(w * 0.40, h * 0.31),
          Offset(w * 0.40, h * 0.69),
          Offset(w * 0.69, h * 0.50),
        ],
        true,
      );
    canvas.drawPath(combined, Paint()..color = color);
  }

  void _paintItvx(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Paint fill = Paint()..color = color;
    final double stroke = h * 0.16;
    final double top = h * 0.14;
    final double bottom = h * 0.88;

    // 'i' dot + stem
    canvas.drawCircle(Offset(w * 0.055, h * 0.22), stroke * 0.56, fill);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(w * 0.022, h * 0.36, w * 0.088, bottom),
        Radius.circular(stroke * 0.25),
      ),
      fill,
    );

    // 't' vertical stem + crossbar
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(w * 0.175, top, w * 0.241, bottom),
        Radius.circular(stroke * 0.25),
      ),
      fill,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(w * 0.125, h * 0.34, w * 0.295, h * 0.48),
        Radius.circular(stroke * 0.25),
      ),
      fill,
    );

    // 'v'
    final Path vPath = Path()
      ..moveTo(w * 0.33, h * 0.34)
      ..lineTo(w * 0.405, h * 0.34)
      ..lineTo(w * 0.475, h * 0.72)
      ..lineTo(w * 0.545, h * 0.34)
      ..lineTo(w * 0.62, h * 0.34)
      ..lineTo(w * 0.512, bottom)
      ..lineTo(w * 0.438, bottom)
      ..close();
    canvas.drawPath(vPath, fill);

    // Bold geometric 'X'
    final Path xBar1 = Path()
      ..moveTo(w * 0.67, top)
      ..lineTo(w * 0.765, top)
      ..lineTo(w * 0.98, bottom)
      ..lineTo(w * 0.885, bottom)
      ..close();
    final Path xBar2 = Path()
      ..moveTo(w * 0.885, top)
      ..lineTo(w * 0.98, top)
      ..lineTo(w * 0.765, bottom)
      ..lineTo(w * 0.67, bottom)
      ..close();
    canvas.drawPath(xBar1, fill);
    canvas.drawPath(xBar2, fill);
  }

  void _paintBbcIplayer(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Paint fill = Paint()..color = color;
    final double barW = w * 0.22;

    // Iconic iPlayer vertical stepped bars + play chevron
    canvas.drawRect(Rect.fromLTWH(w * 0.04, h * 0.08, barW, h * 0.24), fill);
    canvas.drawRect(Rect.fromLTWH(w * 0.04, h * 0.40, barW, h * 0.52), fill);

    final Path chevron = Path()
      ..moveTo(w * 0.36, h * 0.14)
      ..lineTo(w * 0.94, h * 0.50)
      ..lineTo(w * 0.36, h * 0.86)
      ..lineTo(w * 0.36, h * 0.65)
      ..lineTo(w * 0.62, h * 0.50)
      ..lineTo(w * 0.36, h * 0.35)
      ..close();
    canvas.drawPath(chevron, fill);
  }

  void _paintPrimeVideo(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;

    final Paint strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = h * 0.15
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Classic smile curve
    final Path smile = Path()
      ..moveTo(w * 0.08, h * 0.44)
      ..quadraticBezierTo(w * 0.48, h * 0.96, w * 0.88, h * 0.42);
    canvas.drawPath(smile, strokePaint);

    // Angled arrowhead at right end
    final Path arrow = Path()
      ..moveTo(w * 0.72, h * 0.34)
      ..lineTo(w * 0.92, h * 0.38)
      ..lineTo(w * 0.86, h * 0.66);
    canvas.drawPath(arrow, strokePaint..strokeWidth = h * 0.13);
  }

  void _paintChannel4(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Paint fill = Paint()..color = color;

    // Iconic segmented geometric '4'
    // Upper diagonal block
    final Path diag = Path()
      ..moveTo(w * 0.48, h * 0.04)
      ..lineTo(w * 0.66, h * 0.04)
      ..lineTo(w * 0.28, h * 0.58)
      ..lineTo(w * 0.10, h * 0.58)
      ..close();
    canvas.drawPath(diag, fill);

    // Upper right vertical pillar
    canvas.drawRect(Rect.fromLTWH(w * 0.58, h * 0.24, w * 0.20, h * 0.34), fill);

    // Horizontal crossbar
    canvas.drawRect(Rect.fromLTWH(w * 0.06, h * 0.64, w * 0.88, h * 0.16), fill);

    // Lower right stem
    canvas.drawRect(Rect.fromLTWH(w * 0.58, h * 0.84, w * 0.20, h * 0.14), fill);
  }

  void _paintGeneric(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;

    final Paint strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = h * 0.11;

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.06, h * 0.08, w * 0.88, h * 0.70),
        Radius.circular(h * 0.14),
      ),
      strokePaint,
    );

    // Play triangle inside
    final Path play = Path()
      ..addPolygon(
        [
          Offset(w * 0.41, h * 0.27),
          Offset(w * 0.41, h * 0.59),
          Offset(w * 0.65, h * 0.43),
        ],
        true,
      );
    canvas.drawPath(play, Paint()..color = color);

    // Base stand line
    canvas.drawLine(
      Offset(w * 0.30, h * 0.92),
      Offset(w * 0.70, h * 0.92),
      strokePaint..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _ServiceBrandPainter oldDelegate) =>
      oldDelegate.brand != brand || oldDelegate.color != color;
}
