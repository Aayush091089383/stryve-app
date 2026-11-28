import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'floor_models.dart';

/// Canvas units painted around the floor's own bounds on every side.
const double kFloorMapPadding = 10;

class _ArrowMark {
  const _ArrowMark(this.position, this.angle);

  final Offset position;
  final double angle;
}

class _CorridorArt {
  const _CorridorArt(this.path, this.width);

  final Path path;
  final double width;
}

/// All the geometry for one floor, built once.
///
/// Paths and [TextPainter]s are cached here, so a repaint reuses them instead
/// of rebuilding them every frame. A new floor only needs a new instance of
/// this class; nothing in the painter is floor-specific.
class FloorArtwork {
  /// [theme] is the floor's visual language as tuned for the app's current
  /// brightness (see `floorThemeFor`); it defaults to the authored theme, so
  /// every existing caller keeps the exact look it had.
  FloorArtwork(this.plan, {FloorTheme? theme}) : theme = theme ?? plan.theme {
    final resolved = this.theme;
    roomPaths = {
      for (final room in plan.rooms)
        room.code: _rounded(room.rect, resolved.roomRadius),
    };
    zonePaths = {
      for (final room in plan.rooms)
        room.code: [
          for (final zone in room.zones)
            _rounded(zone.rect, resolved.roomRadius * 0.6),
        ],
    };
    _corridors = [
      for (final corridor in plan.corridors)
        _CorridorArt(_polyline(corridor.points), corridor.width),
    ];
    _arrows = _buildArrows();
    gridPath = _buildGrid();
    entranceDistance = _buildEntranceDistance();
    entranceReach = _buildEntranceReach();
    backgroundPicture = _recordBackground();
    arrowPath = Path()
      ..moveTo(-0.55, -0.55)
      ..lineTo(0.65, 0)
      ..lineTo(-0.55, 0.55)
      ..close();
  }

  final FloorPlan plan;

  /// The theme this artwork was built for: cached paths, the background
  /// picture and every label colour belong to it.
  final FloorTheme theme;

  late final Map<String, Path> roomPaths;
  late final Map<String, List<Path>> zonePaths;
  late final List<_CorridorArt> _corridors;
  late final List<_ArrowMark> _arrows;
  late final Path gridPath;
  late final Path arrowPath;

  /// The gradient plus its background pattern, recorded once. Replaying a
  /// picture is a single canvas call per frame: no path replay, no shader
  /// rebuild and no save layer.
  late final ui.Picture backgroundPicture;

  /// The largest distance from the plan's centre to a room centre, used to
  /// order the "scale from the centre" entrance.
  late final double entranceDistance;

  /// The largest distance from the floor's entrance to a room centre, used to
  /// stagger the fade-in.
  late final double entranceReach;

  /// Releases the recorded background. The page owns one artwork per visited
  /// floor and disposes them all when it closes.
  void dispose() => backgroundPicture.dispose();

  double get unitsWidth => plan.size.width + kFloorMapPadding * 2;
  double get unitsHeight => plan.size.height + kFloorMapPadding * 2;

  final Map<String, TextPainter> _textCache = <String, TextPainter>{};

  /// A laid-out, cached [TextPainter]. Labels are painted in canvas units, so
  /// they scale with the viewer instead of being re-laid out per zoom step.
  TextPainter text(
    String value, {
    required double size,
    required Color color,
    bool bold = false,
    double letterSpacing = 0,
  }) {
    final key = '$value|$size|$color|$bold|$letterSpacing';
    final cached = _textCache[key];
    if (cached != null) return cached;

    final painter = TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(
          fontSize: size,
          height: 1.1,
          color: color,
          letterSpacing: letterSpacing,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
        ),
      ),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();

    _textCache[key] = painter;
    return painter;
  }

  static Path _rounded(Rect rect, double radius) =>
      Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));

  static Path _polyline(List<Offset> points) {
    final path = Path();
    if (points.isEmpty) return path;
    path.moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }
    return path;
  }

  Path _buildGrid() {
    final path = Path();
    final width = plan.size.width;
    final height = plan.size.height;
    for (var x = 0.0; x <= width; x += 5) {
      path
        ..moveTo(x, 0)
        ..lineTo(x, height);
    }
    for (var y = 0.0; y <= height; y += 5) {
      path
        ..moveTo(0, y)
        ..lineTo(width, y);
    }
    return path;
  }

  /// Records the gradient and its pattern into one picture.
  ///
  /// This runs once per floor, not per frame. Every style here is a plain
  /// draw of already-built paths - nothing blurs, nothing saves a layer.
  ui.Picture _recordBackground() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final theme = this.theme;
    final outer = Rect.fromLTWH(0, 0, unitsWidth, unitsHeight);
    final colors = theme.gradient;

    canvas.drawRect(
      outer,
      Paint()
        ..shader = ui.Gradient.linear(
          outer.topCenter,
          outer.bottomCenter,
          colors,
          [
            for (var i = 0; i < colors.length; i++)
              colors.length == 1 ? 0.0 : i / (colors.length - 1),
          ],
        ),
    );

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.12
      ..color = theme.gridColor;

    switch (theme.backgroundStyle) {
      case BackgroundStyle.glassGradient:
        break;
      case BackgroundStyle.blueprintGrid:
        canvas.drawPath(gridPath, stroke);
        break;
      case BackgroundStyle.circuitDots:
        canvas.drawPath(_buildDots(), Paint()..color = theme.gridColor);
        canvas.drawPath(
          _buildTraces(),
          stroke
            ..strokeWidth = 0.14
            ..color = theme.gridColor.withValues(
              alpha: theme.gridColor.a * 0.7,
            ),
        );
        break;
      case BackgroundStyle.hexGrid:
        canvas.drawPath(_buildHexGrid(), stroke);
        break;
      case BackgroundStyle.scanlines:
        canvas.drawPath(_buildScanlines(), stroke..strokeWidth = 0.14);
        break;
    }

    return recorder.endRecording();
  }

  /// A dot lattice across the whole canvas, including the painter's padding.
  Path _buildDots() {
    final path = Path();
    const step = 6.0;
    for (var x = step / 2; x < unitsWidth; x += step) {
      for (var y = step / 2; y < unitsHeight; y += step) {
        path.addOval(Rect.fromCircle(center: Offset(x, y), radius: 0.3));
      }
    }
    return path;
  }

  /// Sparse right-angle traces, so the dots read as a circuit rather than a
  /// dot grid.
  Path _buildTraces() {
    final path = Path();
    const step = 24.0;
    for (var x = 12.0; x < unitsWidth; x += step) {
      for (var y = 12.0; y < unitsHeight; y += step) {
        path
          ..moveTo(x, y)
          ..lineTo(x + 6, y)
          ..lineTo(x + 6, y + 4)
          ..moveTo(x + 12, y + 12)
          ..lineTo(x + 12, y + 6)
          ..lineTo(x + 16, y + 6);
      }
    }
    return path;
  }

  /// A tiled pointy-top hexagon lattice.
  Path _buildHexGrid() {
    final path = Path();
    const radius = 3.4;
    final stepX = math.sqrt(3) * radius;
    final stepY = 1.5 * radius;
    var row = 0;
    for (var y = 0.0; y <= unitsHeight + stepY; y += stepY) {
      final offset = row.isOdd ? stepX / 2 : 0.0;
      for (var x = offset; x <= unitsWidth + stepX; x += stepX) {
        _addHexagon(path, Offset(x, y), radius);
      }
      row++;
    }
    return path;
  }

  static void _addHexagon(Path path, Offset centre, double radius) {
    for (var i = 0; i < 6; i++) {
      final angle = math.pi / 3 * i + math.pi / 6;
      final point = Offset(
        centre.dx + radius * math.cos(angle),
        centre.dy + radius * math.sin(angle),
      );
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
  }

  Path _buildScanlines() {
    final path = Path();
    const step = 2.2;
    for (var y = 0.0; y <= unitsHeight; y += step) {
      path
        ..moveTo(0, y)
        ..lineTo(unitsWidth, y);
    }
    return path;
  }

  List<_ArrowMark> _buildArrows() {
    final marks = <_ArrowMark>[];
    for (final corridor in plan.corridors) {
      final points = corridor.points;
      if (points.length < 2) continue;

      final segments = <double>[];
      var total = 0.0;
      for (var i = 0; i < points.length - 1; i++) {
        final length = (points[i + 1] - points[i]).distance;
        segments.add(length);
        total += length;
      }
      if (total <= 0) continue;

      Offset pointAt(double distance) {
        var remaining = distance;
        for (var i = 0; i < segments.length; i++) {
          if (remaining <= segments[i] || i == segments.length - 1) {
            final t = segments[i] == 0
                ? 0.0
                : (remaining / segments[i]).clamp(0.0, 1.0).toDouble();
            return Offset.lerp(points[i], points[i + 1], t) ?? points[i];
          }
          remaining -= segments[i];
        }
        return points.last;
      }

      double angleAt(double distance) {
        var remaining = distance;
        for (var i = 0; i < segments.length; i++) {
          if (remaining <= segments[i] || i == segments.length - 1) {
            final delta = points[i + 1] - points[i];
            return math.atan2(delta.dy, delta.dx);
          }
          remaining -= segments[i];
        }
        final delta = points.last - points[points.length - 2];
        return math.atan2(delta.dy, delta.dx);
      }

      for (var i = 1; i <= corridor.arrows; i++) {
        final at = total * i / (corridor.arrows + 1);
        marks.add(_ArrowMark(pointAt(at), angleAt(at)));
      }
      if (corridor.endArrow) {
        marks.add(_ArrowMark(pointAt(total), angleAt(total)));
      }
    }
    return marks;
  }

  double _buildEntranceReach() {
    if (plan.rooms.isEmpty) return 1;
    final origin =
        plan.entrance ?? Offset(plan.size.width / 2, plan.size.height);
    var largest = 0.0;
    for (final room in plan.rooms) {
      final distance = (room.rect.center - origin).distance;
      if (distance > largest) largest = distance;
    }
    return largest == 0 ? 1 : largest;
  }

  double _buildEntranceDistance() {
    if (plan.rooms.isEmpty) return 1;
    final centre = Offset(plan.size.width / 2, plan.size.height / 2);
    var largest = 0.0;
    for (final room in plan.rooms) {
      final distance = (room.rect.center - centre).distance;
      if (distance > largest) largest = distance;
    }
    return largest == 0 ? 1 : largest;
  }
}

/// The vector each painted amenity symbol is drawn from, in a 1 x 1 box.
/// Shared by the floor canvas and the Legend, so the two cannot drift apart.
final Map<AmenityKind, Path> _amenitySymbols = _buildAmenitySymbols();

/// The vector for each free-standing sign, in the same 1 x 1 box.
final Map<SignKind, Path> _signSymbols = _buildSignSymbols();

Path amenitySymbol(AmenityKind kind) => _amenitySymbols[kind]!;

Path signSymbol(SignKind kind) => _signSymbols[kind]!;

Map<AmenityKind, Path> _buildAmenitySymbols() {
  final water = Path()
    ..moveTo(0.5, 0.12)
    ..quadraticBezierTo(0.86, 0.52, 0.5, 0.88)
    ..quadraticBezierTo(0.14, 0.52, 0.5, 0.12)
    ..close();

  final extinguisher = Path()
    ..addRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0.32, 0.3, 0.36, 0.55),
        const Radius.circular(0.08),
      ),
    )
    ..moveTo(0.38, 0.3)
    ..lineTo(0.38, 0.2)
    ..lineTo(0.62, 0.2)
    ..moveTo(0.56, 0.2)
    ..lineTo(0.72, 0.42);

  final lift = Path()
    ..addRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0.2, 0.14, 0.6, 0.72),
        const Radius.circular(0.06),
      ),
    )
    ..moveTo(0.5, 0.3)
    ..lineTo(0.38, 0.44)
    ..lineTo(0.62, 0.44)
    ..moveTo(0.5, 0.7)
    ..lineTo(0.38, 0.56)
    ..lineTo(0.62, 0.56);

  final stairs = Path()
    ..moveTo(0.12, 0.86)
    ..lineTo(0.38, 0.86)
    ..lineTo(0.38, 0.62)
    ..lineTo(0.62, 0.62)
    ..lineTo(0.62, 0.38)
    ..lineTo(0.86, 0.38);

  final stairsUpDown = Path()
    ..moveTo(0.12, 0.88)
    ..lineTo(0.12, 0.12)
    ..moveTo(0.06, 0.24)
    ..lineTo(0.12, 0.12)
    ..lineTo(0.18, 0.24)
    ..moveTo(0.86, 0.12)
    ..lineTo(0.86, 0.88)
    ..moveTo(0.8, 0.76)
    ..lineTo(0.86, 0.88)
    ..lineTo(0.92, 0.76)
    ..moveTo(0.34, 0.88)
    ..lineTo(0.34, 0.6)
    ..lineTo(0.62, 0.6)
    ..lineTo(0.62, 0.34)
    ..lineTo(0.86, 0.34);

  final ramp = Path()
    ..moveTo(0.1, 0.86)
    ..lineTo(0.86, 0.34)
    ..lineTo(0.86, 0.86)
    ..close()
    ..addOval(Rect.fromCircle(center: const Offset(0.36, 0.5), radius: 0.11));

  // Half round landing: a flat top and a curved underside.
  final landing = Path()
    ..moveTo(0.92, 0.3)
    ..arcTo(Rect.fromLTWH(0.08, 0.1, 0.84, 0.84), 0, math.pi, false)
    ..close();

  return {
    AmenityKind.drinkingWater: water,
    AmenityKind.fireExtinguisher: extinguisher,
    AmenityKind.lift: lift,
    AmenityKind.stairs: stairs,
    AmenityKind.stairsUpDown: stairsUpDown,
    AmenityKind.ramp: ramp,
    AmenityKind.landing: landing,
  };
}

/// A way out (a door with an arrow through it), a filled direction arrow, and
/// the notice board on its two legs.
Map<SignKind, Path> _buildSignSymbols() {
  final exit = Path()
    ..moveTo(0.2, 0.16)
    ..lineTo(0.2, 0.84)
    ..moveTo(0.2, 0.16)
    ..lineTo(0.46, 0.16)
    ..moveTo(0.2, 0.84)
    ..lineTo(0.46, 0.84)
    ..moveTo(0.44, 0.5)
    ..lineTo(0.88, 0.5)
    ..moveTo(0.74, 0.34)
    ..lineTo(0.88, 0.5)
    ..lineTo(0.74, 0.66);

  final direction = Path()
    ..moveTo(0.14, 0.1)
    ..lineTo(0.9, 0.5)
    ..lineTo(0.14, 0.9)
    ..close();

  final noticeBoard = Path()
    ..addRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0.12, 0.1, 0.76, 0.5),
        const Radius.circular(0.05),
      ),
    )
    ..moveTo(0.26, 0.28)
    ..lineTo(0.74, 0.28)
    ..moveTo(0.26, 0.44)
    ..lineTo(0.6, 0.44)
    ..moveTo(0.34, 0.6)
    ..lineTo(0.34, 0.9)
    ..moveTo(0.66, 0.6)
    ..lineTo(0.66, 0.9);

  return {
    SignKind.exit: exit,
    SignKind.direction: direction,
    SignKind.noticeBoard: noticeBoard,
  };
}

/// Paints one floor: background, grid, blocks, corridors, rooms, amenities.
///
/// Repaints only when the selection, the search highlight, the label detail
/// level or the one-shot entrance animation changes - never on a pan or zoom
/// frame, because the labels are painted in canvas units and scale with the
/// viewer.
class FloorPainter extends CustomPainter {
  FloorPainter({
    required this.artwork,
    this.selectedCode,
    this.highlightedCode,
    this.detailVisible = false,
    this.entranceProgress = 1,
  });

  final FloorArtwork artwork;
  final String? selectedCode;
  final String? highlightedCode;

  /// True once the viewer is zoomed in far enough to show room names.
  final bool detailVisible;

  /// 0..1, driven by the page's one-shot entrance controller.
  final double entranceProgress;

  FloorPlan get plan => artwork.plan;
  FloorTheme get theme => artwork.theme;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || artwork.unitsWidth <= 0) return;
    final scale = size.width / artwork.unitsWidth;

    canvas.save();
    canvas.scale(scale);
    // One cached picture: gradient + pattern. Nothing is rebuilt per frame.
    canvas.drawPicture(artwork.backgroundPicture);

    canvas.save();
    canvas.translate(kFloorMapPadding, kFloorMapPadding);
    _paintBlocks(canvas);
    _paintCorridors(canvas);
    _paintRooms(canvas);
    _paintAmenities(canvas);
    _paintSigns(canvas);
    _paintExitArrows(canvas);
    _paintYouAreHere(canvas);
    canvas.restore();

    canvas.restore();
  }

  void _paintBlocks(Canvas canvas) {
    for (final block in plan.blocks) {
      final rrect = RRect.fromRectAndRadius(
        block.rect,
        Radius.circular(theme.roomRadius),
      );
      final category = block.category;
      canvas.drawRRect(
        rrect,
        Paint()
          ..color = category == null
              ? theme.blockFill
              : theme
                    .colorFor(category)
                    .withValues(alpha: theme.roomFillOpacity),
      );
      canvas.drawRRect(
        rrect,
        Paint()
          ..style = block.outlined ? PaintingStyle.stroke : PaintingStyle.fill
          ..strokeWidth = 0.22
          ..color = block.outlined
              ? theme.blockStroke
              : theme.blockStroke.withValues(alpha: 0),
      );
      if (block.label.isEmpty) continue;
      final label = artwork.text(
        block.label,
        size: 3,
        color: theme.mutedLabel,
        bold: true,
        letterSpacing: 0.5,
      );
      label.paint(
        canvas,
        Offset(
          block.rect.center.dx - label.width / 2,
          block.rect.center.dy - label.height / 2,
        ),
      );
    }
  }

  void _paintCorridors(Canvas canvas) {
    for (final corridor in artwork._corridors) {
      // A zero-width corridor only contributes its arrows.
      if (corridor.width <= 0) continue;
      canvas.drawPath(
        corridor.path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = corridor.width
          ..color = theme.corridorColor,
      );
    }

    final arrowPaint = Paint()..color = theme.corridorArrowColor;
    for (final mark in artwork._arrows) {
      canvas.save();
      canvas.translate(mark.position.dx, mark.position.dy);
      canvas.rotate(mark.angle);
      canvas.drawPath(artwork.arrowPath, arrowPaint);
      canvas.restore();
    }
  }

  void _paintRooms(Canvas canvas) {
    for (final room in plan.drawOrder) {
      final progress = _entranceFor(room);
      if (progress <= 0) continue;
      _paintRoom(canvas, room, progress);
    }

    final highlighted = _roomByCode(highlightedCode);
    if (highlighted != null) {
      _paintFocus(canvas, highlighted, theme.secondaryAccent, 1);
    }
    final selected = _roomByCode(selectedCode);
    if (selected != null) {
      _paintFocus(canvas, selected, theme.accent, 0.8);
    }
  }

  void _paintRoom(Canvas canvas, Room room, double progress) {
    final path = artwork.roomPaths[room.code];
    if (path == null) return;

    final radius = theme.roomRadius;
    if (theme.softShadow) {
      final shadow = Rect.fromLTWH(
        room.rect.left,
        room.rect.top + 1.1,
        room.rect.width,
        room.rect.height,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(shadow, Radius.circular(radius)),
        Paint()
          ..color = theme.shadowColor.withValues(
            alpha: theme.shadowColor.a * progress,
          ),
      );
    }

    canvas.save();
    if (theme.entranceStyle == EntranceStyle.scaleFromCentre) {
      final scale = 0.92 + 0.08 * progress;
      canvas.translate(room.rect.center.dx, room.rect.center.dy);
      canvas.scale(scale);
      canvas.translate(-room.rect.center.dx, -room.rect.center.dy);
    } else if (theme.entranceStyle == EntranceStyle.fadeFromEntrance) {
      // A short lift as it fades in; the fill's own alpha does the fade.
      canvas.translate(0, (1 - progress) * 2.2);
    } else {
      canvas.translate(-(1 - progress) * 6, 0);
    }

    final fill = room.fillColor ?? theme.colorFor(room.category);
    canvas.drawPath(
      path,
      Paint()..color = fill.withValues(alpha: theme.roomFillOpacity * progress),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.35
        ..color = theme.roomStroke.withValues(alpha: 0.85 * progress),
    );

    if (theme.blueprintOutlines) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          room.rect.deflate(0.9),
          Radius.circular(radius * 0.7),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.16
          ..color = theme.roomStroke.withValues(alpha: 0.28 * progress),
      );
      _paintZones(canvas, room, progress);
    }

    if (progress > 0.55) _paintRoomLabel(canvas, room, progress);
    canvas.restore();
  }

  void _paintZones(Canvas canvas, Room room, double progress) {
    final paths = artwork.zonePaths[room.code];
    if (paths == null || paths.isEmpty) return;

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.14
      ..color = theme.roomStroke.withValues(alpha: 0.4 * progress);

    for (var i = 0; i < room.zones.length && i < paths.length; i++) {
      final zone = room.zones[i];
      canvas.drawPath(paths[i], stroke);
      final label = artwork.text(
        theme.uppercaseLabels ? zone.label.toUpperCase() : zone.label,
        size: 1.9,
        color: theme.mutedLabel.withValues(alpha: 0.95),
        letterSpacing: 0.1,
      );
      label.paint(
        canvas,
        Offset(zone.rect.left + 1.3, zone.rect.center.dy - label.height / 2),
      );
    }
  }

  void _paintRoomLabel(Canvas canvas, Room room, double progress) {
    final rect = room.rect;
    if (rect.width < 2.4 || rect.height < 2.4) return;

    final upper = theme.uppercaseLabels;
    final maxWidth = rect.width - 1.6;
    final code = upper ? room.code.toUpperCase() : room.code;

    var size = math.min(3.4, rect.width * 0.22);
    if (size < 1.5) size = 1.5;
    var painter = artwork.text(
      code,
      size: size,
      color: theme.roomLabel.withValues(alpha: progress),
      bold: true,
      letterSpacing: upper ? 0.12 : 0,
    );
    while (painter.width > maxWidth && size > 1.4) {
      size -= 0.25;
      painter = artwork.text(
        code,
        size: size,
        color: theme.roomLabel.withValues(alpha: progress),
        bold: true,
        letterSpacing: upper ? 0.12 : 0,
      );
    }
    if (painter.width > maxWidth) return;

    TextPainter? namePainter;
    if (detailVisible && rect.height >= 8 && rect.width >= 7) {
      final name = upper ? room.shortName.toUpperCase() : room.shortName;
      final candidate = artwork.text(
        name,
        size: 1.9,
        color: theme.mutedLabel.withValues(alpha: progress),
        letterSpacing: 0.04,
      );
      if (candidate.width <= maxWidth &&
          painter.height + candidate.height + 1 <= rect.height - 1) {
        namePainter = candidate;
      }
    }

    final top = room.zones.isNotEmpty
        ? rect.top + 1.2
        : rect.center.dy - (namePainter == null ? painter.height / 2 : 2.2);
    painter.paint(
      canvas,
      Offset(rect.left + (rect.width - painter.width) / 2, top),
    );
    if (namePainter != null) {
      namePainter.paint(
        canvas,
        Offset(
          rect.left + (rect.width - namePainter.width) / 2,
          top + painter.height + 0.4,
        ),
      );
    }
  }

  void _paintFocus(Canvas canvas, Room room, Color color, double width) {
    final path = artwork.roomPaths[room.code];
    if (path == null) return;
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width * 3.2
        ..color = color.withValues(alpha: 0.18),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = color,
    );
  }

  void _paintAmenities(Canvas canvas) {
    for (final amenity in plan.amenities) {
      final side = math.min(amenity.rect.width, amenity.rect.height) * 0.8;
      if (side <= 0) continue;
      canvas.drawCircle(
        amenity.rect.center,
        side * 0.55,
        Paint()..color = theme.amenityBackdrop,
      );
      _paintGlyph(
        canvas,
        amenitySymbol(amenity.kind),
        amenity.rect.center,
        side,
        theme.amenityColor,
      );
    }
  }

  /// Keeps a symbol's centre far enough from the plan's edges that its badge
  /// can never be clipped by the painter's padding.
  Offset _clampPoint(Offset point, double radius) {
    final bounds = plan.bounds;
    if (bounds.width <= radius * 2 || bounds.height <= radius * 2) return point;
    return Offset(
      point.dx.clamp(bounds.left + radius, bounds.right - radius).toDouble(),
      point.dy.clamp(bounds.top + radius, bounds.bottom - radius).toDouble(),
    );
  }

  /// Draws one icon from the shared symbol set, centred on [centre].
  void _paintGlyph(
    Canvas canvas,
    Path path,
    Offset centre,
    double side,
    Color color, {
    bool filled = false,
  }) {
    canvas.save();
    canvas.translate(centre.dx - side / 2, centre.dy - side / 2);
    canvas.scale(side);
    canvas.drawPath(
      path,
      Paint()
        ..style = filled ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = 0.09
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
    canvas.restore();
  }

  /// Free-standing signs: a small round badge with its icon and no caption.
  ///
  /// The words that used to sit here ("EXIT", "Towards Exit") crowded the
  /// walkways and clipped at the plan's edges; every one of them is now named
  /// and explained in the Legend instead.
  void _paintSigns(Canvas canvas) {
    for (final label in plan.labels) {
      const radius = 1.7;
      final centre = _clampPoint(label.position, radius);
      canvas.drawCircle(centre, radius, Paint()..color = theme.badgeFill);
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.16
          ..color = theme.badgeText.withValues(alpha: 0.4),
      );
      _paintGlyph(
        canvas,
        signSymbol(label.kind),
        centre,
        radius * 1.4,
        theme.badgeText,
        filled: label.kind == SignKind.direction,
      );
    }
  }

  /// A plain arrow at the edge of the plan - the way to the next building. No
  /// caption: the Legend names every arrow, so the walkways stay clear.
  void _paintExitArrows(Canvas canvas) {
    for (final arrow in plan.arrows) {
      final direction = arrow.pointsRight ? 1.0 : -1.0;
      canvas.save();
      canvas.translate(arrow.position.dx, arrow.position.dy);
      canvas.scale(direction * 1.6, 1.6);
      canvas.drawPath(artwork.arrowPath, Paint()..color = theme.accent);
      canvas.restore();
    }
  }

  /// The "you are here" ring with the notice board it stands at drawn inside
  /// it. Icons only - "Notice board" is named in the Legend, not on the map.
  void _paintYouAreHere(Canvas canvas) {
    final marker = plan.youAreHere;
    if (marker == null) return;

    const radius = 2.1;
    final centre = _clampPoint(marker.position, radius);

    canvas.drawCircle(
      centre,
      radius,
      Paint()..color = theme.accent.withValues(alpha: 0.22),
    );
    canvas.drawCircle(
      centre,
      radius * 0.8,
      Paint()..color = theme.amenityBackdrop,
    );
    canvas.drawCircle(
      centre,
      radius * 0.8,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.16
        ..color = theme.accent.withValues(alpha: 0.65),
    );
    _paintGlyph(
      canvas,
      signSymbol(SignKind.noticeBoard),
      centre,
      radius * 1.05,
      theme.amenityColor,
    );
  }

  Room? _roomByCode(String? code) {
    if (code == null) return null;
    for (final room in plan.rooms) {
      if (room.code == code) return room;
    }
    return null;
  }

  /// Staggered 0..1 arrival for one room.
  ///
  /// The style comes from the building: the workshop fades outward from its
  /// entrance, the main building spreads from the middle, the laboratory
  /// building slides in from the left.
  double _entranceFor(Room room) {
    final raw = entranceProgress.clamp(0.0, 1.0).toDouble();
    if (raw >= 1) return 1;
    if (raw <= 0) return 0;

    final double start;
    if (theme.entranceStyle == EntranceStyle.fadeFromEntrance) {
      final origin =
          plan.entrance ?? Offset(plan.size.width / 2, plan.size.height);
      final distance =
          (room.rect.center - origin).distance / artwork.entranceReach;
      start = distance.clamp(0.0, 1.0).toDouble() * 0.55;
    } else if (theme.entranceStyle == EntranceStyle.scaleFromCentre) {
      final centre = Offset(plan.size.width / 2, plan.size.height / 2);
      final distance =
          (room.rect.center - centre).distance / artwork.entranceDistance;
      start = distance.clamp(0.0, 1.0).toDouble() * 0.35;
    } else {
      final width = plan.size.width;
      final fromLeft = width == 0
          ? 0.0
          : (room.rect.center.dx / width).clamp(0.0, 1.0).toDouble();
      start = fromLeft * 0.45;
    }

    final span = 1 - start;
    if (span <= 0.0001) return 1;
    return ((raw - start) / span).clamp(0.0, 1.0).toDouble();
  }

  @override
  bool shouldRepaint(covariant FloorPainter oldDelegate) {
    return oldDelegate.artwork != artwork ||
        oldDelegate.selectedCode != selectedCode ||
        oldDelegate.highlightedCode != highlightedCode ||
        oldDelegate.detailVisible != detailVisible ||
        oldDelegate.entranceProgress != entranceProgress;
  }
}
