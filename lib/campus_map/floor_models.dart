import 'dart:ui';

/// What kind of space a room is. The actual colour is supplied by the floor's
/// [FloorTheme], so the same category can read as blueprint pink on one floor
/// and pastel pink on the next.
enum RoomCategory {
  lab,
  testing,
  workshop,
  instructional,
  classroom,
  tutorial,
  commonRoom,
  computerCentre,
  faculty,
  storage,
  office,
  hall,
  canteen,
  washroom,
  utility,
  openArea,
}

extension RoomCategoryLabel on RoomCategory {
  String get label {
    switch (this) {
      case RoomCategory.lab:
        return 'Laboratory';
      case RoomCategory.testing:
        return 'Testing lab';
      case RoomCategory.workshop:
        return 'Workshop';
      case RoomCategory.instructional:
        return 'Instructional area';
      case RoomCategory.classroom:
        return 'Classroom';
      case RoomCategory.tutorial:
        return 'Tutorial';
      case RoomCategory.commonRoom:
        return 'Common room';
      case RoomCategory.computerCentre:
        return 'Computer centre';
      case RoomCategory.faculty:
        return 'Faculty';
      case RoomCategory.storage:
        return 'Storage';
      case RoomCategory.office:
        return 'Office';
      case RoomCategory.hall:
        return 'Hall';
      case RoomCategory.canteen:
        return 'Canteen';
      case RoomCategory.washroom:
        return 'Washroom';
      case RoomCategory.utility:
        return 'Utility';
      case RoomCategory.openArea:
        return 'Open area';
    }
  }
}

/// The small painted symbols placed on a floor.
enum AmenityKind {
  drinkingWater,
  fireExtinguisher,
  lift,
  stairs,
  stairsUpDown,
  ramp,

  /// The half-round landing at the foot of a staircase.
  landing,
}

extension AmenityKindLabel on AmenityKind {
  String get label {
    switch (this) {
      case AmenityKind.drinkingWater:
        return 'Drinking water';
      case AmenityKind.fireExtinguisher:
        return 'Fire extinguisher';
      case AmenityKind.lift:
        return 'Lift';
      case AmenityKind.stairs:
        return 'Stairs';
      case AmenityKind.stairsUpDown:
        return 'Stairs up/down';
      case AmenityKind.ramp:
        return 'Ramp';
      case AmenityKind.landing:
        return 'Landing';
    }
  }

  /// What the symbol means, in one line, for the Legend.
  String get description {
    switch (this) {
      case AmenityKind.drinkingWater:
        return 'Drinking water point.';
      case AmenityKind.fireExtinguisher:
        return 'Fire extinguisher on the wall.';
      case AmenityKind.lift:
        return 'Lift between floors.';
      case AmenityKind.stairs:
        return 'Staircase to the floor above or below.';
      case AmenityKind.stairsUpDown:
        return 'Staircase with an up flight and a down flight.';
      case AmenityKind.ramp:
        return 'Wheelchair ramp.';
      case AmenityKind.landing:
        return 'Half-round landing at the foot of the stairs.';
    }
  }
}

/// A free-standing sign on the plan: a way out, the notice board, or the arrow
/// pointing along a corridor.
///
/// Signs are drawn as icons only. Their names and meanings live in the Legend,
/// so no caption is ever laid over a walkway.
enum SignKind { exit, direction, noticeBoard }

extension SignKindInfo on SignKind {
  String get label {
    switch (this) {
      case SignKind.exit:
        return 'Exit / Passage';
      case SignKind.direction:
        return 'Directional arrow';
      case SignKind.noticeBoard:
        return 'Notice board';
    }
  }

  String get description {
    switch (this) {
      case SignKind.exit:
        return 'A way out of this floor - the doorway to the stairs, the lift or outside.';
      case SignKind.direction:
        return 'Points along the corridor it stands on, towards the way out or the next building.';
      case SignKind.noticeBoard:
        return 'The board where campus notices are posted. The ring around it marks where you are.';
    }
  }
}

/// How rooms arrive when a floor is opened. Short, one shot, no loop.
///
/// The style belongs to the building, so every floor of one building uses the
/// same value: the Workshop fades in from its entrance, the Main Building grows
/// gently from the middle, and the Laboratory Building slides in from the side.
enum EntranceStyle {
  /// Fade in, staggered outward from the floor's entrance.
  fadeFromEntrance,

  /// Grow gently out from the middle of the plan.
  scaleFromCentre,

  /// Slide in from the left edge, staggered left to right.
  slideFromSide,
}

/// How the floor's background is drawn. Every style is recorded once into a
/// cached [Picture], so a pan or a zoom frame only replays that picture instead
/// of rebuilding a path or a shader.
enum BackgroundStyle {
  /// Engineering drafting grid over the gradient (the workshop).
  blueprintGrid,

  /// Plain gradient - the app's light fake-glass language.
  glassGradient,

  /// A dot lattice with sparse circuit traces (dark technical floors).
  circuitDots,

  /// A tiled hexagon lattice (dark technical floors).
  hexGrid,

  /// Fine horizontal scanlines (dark technical floors).
  scanlines,
}

/// A labelled area inside a bigger room (the workshop's Fitting / Welding /
/// Carpentry bays).
class RoomZone {
  const RoomZone({required this.label, required this.rect});

  final String label;
  final Rect rect;
}

/// One room, in canvas units. Positions are schematic, exactly as supplied by
/// the department - nothing here is inferred or guessed.
class Room {
  Room({
    required this.code,
    required this.name,
    required this.rect,
    required this.category,
    String? shortName,
    this.note,
    this.fillColor,
    this.isSubRoom = false,
    this.zones = const [],
  }) : shortName = shortName ?? name;

  /// The room code shown on the map ("WL03"). Rooms that have no printed code
  /// use their name here so search and the room list still work.
  final String code;

  /// The full name, as printed.
  final String name;

  /// The shorter form drawn under the code when the map is zoomed in.
  final String shortName;

  final Rect rect;
  final RoomCategory category;

  /// An honest verbatim note from the source data, shown in the detail sheet.
  final String? note;

  /// A fill that overrides the theme's category colour, for the few rooms the
  /// printed wall map colours differently from their category.
  final Color? fillColor;

  /// A block that sits inside another room (a cabin, a reserved corner). It is
  /// drawn on top of its parent and kept out of search and the room list.
  final bool isSubRoom;

  final List<RoomZone> zones;

  bool contains(Offset point) => rect.contains(point);
}

/// A painted symbol. Point amenities use a small square around the given spot.
class Amenity {
  const Amenity({required this.kind, required this.rect});

  final AmenityKind kind;
  final Rect rect;
}

/// A corridor path with its direction arrows.
class Corridor {
  const Corridor({
    required this.points,
    this.width = 6,
    this.arrows = 2,
    this.endArrow = false,
    this.endLabel,
  });

  final List<Offset> points;

  /// The band's thickness. A width of 0 keeps the band invisible and draws
  /// only the direction arrows - for a run already covered by a corridor
  /// rectangle.
  final double width;

  /// How many arrows are spread evenly along the path.
  final int arrows;

  /// An extra arrow at the last point.
  final bool endArrow;

  /// A caption pinned under the last point ("Towards Laboratory Building").
  final String? endLabel;
}

/// A neutral, non-room block: the stage, the entrance canopy.
class MapBlock {
  const MapBlock({
    required this.label,
    required this.rect,
    this.outlined = false,
    this.category,
  });

  final String label;
  final Rect rect;
  final bool outlined;

  /// When set, the block is filled with its category's colour instead of the
  /// neutral block fill. An empty label draws no caption.
  final RoomCategory? category;
}

/// A free-standing sign pinned at one spot on the plan.
///
/// The icon comes from [kind]; [text] is the sign's own name, kept for
/// accessibility and for the Legend - it is never painted on the canvas.
class MapLabel {
  const MapLabel(this.text, this.position, {this.kind = SignKind.direction});

  final String text;
  final Offset position;
  final SignKind kind;
}

/// A direction arrow pinned at one spot on the plan - the way to the next
/// building at the right edge. Only the arrow is painted; [label] names the
/// destination for the Legend.
class MapArrow {
  const MapArrow(this.label, this.position, {this.pointsRight = true});

  final String label;
  final Offset position;
  final bool pointsRight;
}

/// The "you are here" pin.
class YouAreHereMarker {
  const YouAreHereMarker({required this.label, required this.position});

  final String label;
  final Offset position;
}

/// The four colours that identify a floor at a glance: its background, its two
/// accents and the colour its labels are written in.
class FloorPalette {
  const FloorPalette({
    required this.background,
    required this.accent,
    required this.secondary,
    required this.label,
  });

  /// The background colours, top to bottom.
  final List<Color> background;

  final Color accent;
  final Color secondary;
  final Color label;
}

/// The visual language of one floor. Every colour, corner radius and motion
/// choice lives here, so a new floor is data, not widget code.
class FloorTheme {
  const FloorTheme({
    required this.id,
    required this.gradient,
    required this.accent,
    required this.secondaryAccent,
    required this.categoryColors,
    required this.corridorColor,
    required this.corridorArrowColor,
    required this.roomStroke,
    required this.roomLabel,
    required this.mutedLabel,
    required this.badgeFill,
    required this.badgeText,
    required this.blockFill,
    required this.blockStroke,
    required this.amenityBackdrop,
    required this.amenityColor,
    this.shadowColor = const Color(0x00000000),
    this.gridColor = const Color(0x00000000),
    this.roomFillOpacity = 1,
    this.roomRadius = 3,
    this.uppercaseLabels = false,
    this.blueprintOutlines = false,
    this.softShadow = false,
    this.backgroundStyle = BackgroundStyle.glassGradient,
    this.entranceStyle = EntranceStyle.scaleFromCentre,
  });

  final String id;

  /// Background gradient, top to bottom.
  final List<Color> gradient;

  final Color accent;
  final Color secondaryAccent;
  final Map<RoomCategory, Color> categoryColors;

  final Color corridorColor;
  final Color corridorArrowColor;
  final Color roomStroke;
  final Color roomLabel;
  final Color mutedLabel;

  final Color badgeFill;
  final Color badgeText;
  final Color blockFill;
  final Color blockStroke;

  final Color amenityBackdrop;
  final Color amenityColor;
  final Color shadowColor;

  /// The colour of the background pattern (grid, dots, hexagons, scanlines).
  /// Fully transparent means no pattern.
  final Color gridColor;

  final double roomFillOpacity;
  final double roomRadius;
  final bool uppercaseLabels;

  /// Draws the double, engineering-drawing outline.
  final bool blueprintOutlines;

  /// Draws a cheap offset shadow (no blur filter) under each room.
  final bool softShadow;

  final EntranceStyle entranceStyle;

  /// How the background gradient and its pattern are drawn.
  final BackgroundStyle backgroundStyle;

  Color colorFor(RoomCategory category) => categoryColors[category] ?? accent;

  /// True when this theme was authored for a dark canvas (the blueprint and
  /// the laboratory floors). [floorThemeFor] uses it to decide whether the
  /// current app brightness already matches, so a light floor is never
  /// converted twice.
  bool get isDarkSurface =>
      gradient.isNotEmpty && gradient.first.computeLuminance() < 0.35;

  /// The floor's identifying colours, in one place.
  FloorPalette get palette => FloorPalette(
    background: gradient,
    accent: accent,
    secondary: secondaryAccent,
    label: roomLabel,
  );
}

/// One floor: its theme plus its geometry. Adding a floor means adding another
/// instance of this class to [floorPlans] - no screen code changes.
class FloorPlan {
  const FloorPlan({
    required this.id,
    required this.buildingId,
    required this.buildingName,
    required this.floorLabel,
    required this.badge,
    required this.size,
    required this.theme,
    required this.rooms,
    this.amenities = const [],
    this.corridors = const [],
    this.blocks = const [],
    this.labels = const [],
    this.arrows = const [],
    this.youAreHere,
    this.entrance,
  });

  /// Stable per-floor id, unique across every building.
  final String id;

  /// The building this floor belongs to ("workshop", "main", "lab"). Floors
  /// with the same id are offered together on the picker's floor row.
  final String buildingId;

  /// The building's printed name, shown on the picker and on search hits.
  final String buildingName;

  /// The floor's own name inside its building: "Ground", "1st", "2nd".
  final String floorLabel;

  /// The big badge in the map header, e.g. "MAIN - 2".
  final String badge;

  /// The floor's own bounds, in canvas units. The painter adds padding around
  /// this, it is not part of the data.
  final Size size;

  final FloorTheme theme;
  final List<Room> rooms;
  final List<Amenity> amenities;
  final List<Corridor> corridors;
  final List<MapBlock> blocks;
  final List<MapLabel> labels;
  final List<MapArrow> arrows;
  final YouAreHereMarker? youAreHere;

  /// Where a visitor arrives, used to stagger the entrance animation.
  final Offset? entrance;

  /// How this floor is named wherever it is listed: "Main Building - 2nd
  /// Floor". Nothing here is inferred from the id.
  String get placeLabel => '$buildingName - $floorLabel Floor';

  /// Kept for the existing call sites; identical to [placeLabel].
  String get title => placeLabel;

  Rect get bounds => Rect.fromLTWH(0, 0, size.width, size.height);

  /// Rooms a visitor can look up: sub-blocks are details of their parent.
  Iterable<Room> get listedRooms => rooms.where((room) => !room.isSubRoom);

  /// Open areas are painted first so the rooms standing on them stay visible,
  /// and declared sub-blocks last so they always sit on top of their parent,
  /// whatever order the data lists them in.
  List<Room> get drawOrder => [
    ...rooms.where(
      (room) => room.category == RoomCategory.openArea && !room.isSubRoom,
    ),
    ...rooms.where(
      (room) => room.category != RoomCategory.openArea && !room.isSubRoom,
    ),
    ...rooms.where((room) => room.isSubRoom),
  ];

  List<RoomCategory> get categoriesPresent {
    final seen = <RoomCategory>{};
    for (final room in rooms) {
      if (room.isSubRoom) continue;
      seen.add(room.category);
    }
    return [
      for (final category in RoomCategory.values)
        if (seen.contains(category)) category,
    ];
  }

  /// The topmost room under [point], or null over a corridor.
  Room? roomAt(Offset point) {
    final ordered = drawOrder;
    for (var i = ordered.length - 1; i >= 0; i--) {
      if (ordered[i].contains(point)) return ordered[i];
    }
    return null;
  }
}

/// A room together with the floor it belongs to - what a cross-floor search
/// returns so the screen can switch floors first.
class RoomHit {
  const RoomHit({required this.plan, required this.room});

  final FloorPlan plan;
  final Room room;
}

/// Case-insensitive partial search across the given floors.
///
/// A room matches when the query is part of its code, its printed name, its
/// short name, its category ("laboratory", "classroom") or the building and
/// floor it stands on - so "lab", "classroom" or "main building" reaches a
/// room without knowing its number. Every floor of every building is searched,
/// not just the one on screen.
///
/// Sub-blocks are skipped: they are part of their parent, not a destination.
List<RoomHit> searchRooms(Iterable<FloorPlan> plans, String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return const [];

  final hits = <RoomHit>[];
  for (final plan in plans) {
    final place = plan.placeLabel.toLowerCase();
    final building = plan.buildingName.toLowerCase();
    final floor = plan.floorLabel.toLowerCase();
    final badge = plan.badge.toLowerCase();
    final placeMatches =
        place.contains(needle) ||
        building.contains(needle) ||
        floor.contains(needle) ||
        badge.contains(needle);

    for (final room in plan.rooms) {
      if (room.isSubRoom) continue;
      if (placeMatches ||
          room.code.toLowerCase().contains(needle) ||
          room.name.toLowerCase().contains(needle) ||
          room.shortName.toLowerCase().contains(needle) ||
          room.category.label.toLowerCase().contains(needle)) {
        hits.add(RoomHit(plan: plan, room: room));
      }
    }
  }
  return hits;
}

/// One building with the floors it offers, in data order.
class BuildingGroup {
  const BuildingGroup({
    required this.id,
    required this.name,
    required this.floors,
  });

  final String id;
  final String name;
  final List<FloorPlan> floors;

  /// A one-floor building hides its floor row: the floor chips would repeat the
  /// building chip.
  bool get hasFloorPicker => floors.length > 1;
}

/// Groups [plans] by building, keeping the order the buildings first appear.
///
/// Buildings are data, not a fixed list: adding a floor for a new building id
/// creates its chip with no UI change.
List<BuildingGroup> groupByBuilding(Iterable<FloorPlan> plans) {
  final order = <String>[];
  final floors = <String, List<FloorPlan>>{};
  final names = <String, String>{};

  for (final plan in plans) {
    final list = floors[plan.buildingId];
    if (list == null) {
      order.add(plan.buildingId);
      floors[plan.buildingId] = <FloorPlan>[plan];
      names[plan.buildingId] = plan.buildingName;
    } else {
      list.add(plan);
    }
  }

  return [
    for (final id in order)
      BuildingGroup(
        id: id,
        name: names[id]!,
        floors: List<FloorPlan>.unmodifiable(floors[id]!),
      ),
  ];
}
