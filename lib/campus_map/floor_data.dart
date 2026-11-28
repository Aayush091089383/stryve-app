import 'dart:ui';

import 'floor_models.dart';

/// The pastel hues of the light themes. A category keeps its own hue - green
/// classroom, blue lab and tutorial, pink common room and faculty, tan computer
/// centre, grey open area - on every light floor, so the legend means the same
/// thing wherever a visitor opens it.
const Map<RoomCategory, Color> lightCategoryColors = {
  RoomCategory.lab: Color(0xFFCDDCF7),
  RoomCategory.testing: Color(0xFFF7C9DA),
  RoomCategory.workshop: Color(0xFFC7D6F2),
  RoomCategory.instructional: Color(0xFFCBEBD9),
  RoomCategory.classroom: Color(0xFFCFEBDC),
  RoomCategory.tutorial: Color(0xFFCDDCF7),
  RoomCategory.commonRoom: Color(0xFFF7CDDF),
  RoomCategory.computerCentre: Color(0xFFF5DFC4),
  RoomCategory.faculty: Color(0xFFF3D6E4),
  RoomCategory.storage: Color(0xFFF7DCC2),
  RoomCategory.office: Color(0xFFFBE9AE),
  RoomCategory.hall: Color(0xFFFAD3AE),
  RoomCategory.canteen: Color(0xFFDCE3EC),
  RoomCategory.washroom: Color(0xFFD3E0EC),
  RoomCategory.utility: Color(0xFFE0E7EE),
  RoomCategory.openArea: Color(0xFFE3EEFA),
};

/// The same hues, saturated for the dark technical floors.
const Map<RoomCategory, Color> darkCategoryColors = {
  RoomCategory.lab: Color(0xFF4FA8E8),
  RoomCategory.testing: Color(0xFFE86A9A),
  RoomCategory.workshop: Color(0xFF558BD6),
  RoomCategory.instructional: Color(0xFF38C172),
  RoomCategory.classroom: Color(0xFF38C172),
  RoomCategory.tutorial: Color(0xFF4FA8E8),
  RoomCategory.commonRoom: Color(0xFFE86A9A),
  RoomCategory.computerCentre: Color(0xFFF0A868),
  RoomCategory.faculty: Color(0xFFD98BB0),
  RoomCategory.storage: Color(0xFFF0A868),
  RoomCategory.office: Color(0xFFF2C14E),
  RoomCategory.hall: Color(0xFFFF7A2F),
  RoomCategory.canteen: Color(0xFF8B9BB0),
  RoomCategory.washroom: Color(0xFF6E8BA8),
  RoomCategory.utility: Color(0xFF778DA3),
  RoomCategory.openArea: Color(0xFF5E7C99),
};

/// Blends [b] over [a] by [t] (0 keeps [a], 1 is all [b]).
Color _mix(Color a, Color b, double t) =>
    Color.alphaBlend(b.withValues(alpha: t), a);

/// The deep obsidian canvas an adapted light floor is drawn on.
const Color _darkCanvas = Color(0xFF14171E);

/// The dark slate card the badges and pills sit on.
const Color _darkCard = Color(0xFF1E2129);

/// Lightens a signature colour just enough to read on the obsidian canvas.
Color _liftForDark(Color color) => color.computeLuminance() < 0.28
    ? _mix(color, const Color(0xFFFFFFFF), 0.3)
    : color;

/// Darkens a signature colour just enough to read on a frosted white canvas.
Color _darkenForLight(Color color) => color.computeLuminance() > 0.42
    ? _mix(color, const Color(0xFF10151C), 0.45)
    : color;

/// The same floor signature tuned for the app's current [brightness].
///
/// A theme is authored once, for the canvas it was drawn on: the blueprint and
/// the laboratory floors are dark, the main building floors are light. This
/// keeps the per-floor identity - accent hue, background pattern, corner
/// radius, entrance motion - and swaps only the surface and label colours, so
/// the map is native to both Light Mode and Dark Mode instead of showing a
/// bright block in a dark app (or a black slab in a light one).
///
/// The returned theme keeps the authored [FloorTheme.id], because it is the
/// same floor language, just re-tuned. Returning the receiver unchanged when
/// the brightness already matches keeps this free on the common path.
FloorTheme floorThemeFor(FloorTheme theme, Brightness brightness) {
  final wantsDark = brightness == Brightness.dark;
  if (wantsDark == theme.isDarkSurface) return theme;
  return wantsDark ? _darkVersionOf(theme) : _lightVersionOf(theme);
}

/// A light (or blueprint) theme re-tuned for Dark Mode: obsidian surfaces, a
/// hairline border, light text and the building's accent as the active tint.
FloorTheme _darkVersionOf(FloorTheme theme) {
  final accent = _liftForDark(theme.accent);
  final secondary = _liftForDark(theme.secondaryAccent);
  final top = _mix(_darkCanvas, accent, 0.1);
  final middle = _mix(_darkCard, accent, 0.16);

  return FloorTheme(
    id: theme.id,
    gradient: [top, middle, top],
    accent: accent,
    secondaryAccent: secondary,
    categoryColors: darkCategoryColors,
    corridorColor: const Color(0x14FFFFFF),
    corridorArrowColor: accent.withValues(alpha: 0.8),
    roomStroke: const Color(0x38FFFFFF),
    roomLabel: const Color(0xFFE8EEF8),
    mutedLabel: const Color(0xFF9FB0C4),
    badgeFill: _darkCard,
    badgeText: accent,
    blockFill: const Color(0x0DFFFFFF),
    blockStroke: const Color(0x1FFFFFFF),
    amenityBackdrop: const Color(0xE614171E),
    amenityColor: accent,
    shadowColor: const Color(0x80000000),
    gridColor: _mix(
      const Color(0xFFFFFFFF),
      accent,
      0.5,
    ).withValues(alpha: 0.1),
    // Saturated category fills at full opacity would glare on the dark canvas.
    roomFillOpacity: 0.72,
    roomRadius: theme.roomRadius,
    uppercaseLabels: theme.uppercaseLabels,
    blueprintOutlines: theme.blueprintOutlines,
    softShadow: theme.softShadow,
    backgroundStyle: theme.backgroundStyle,
    entranceStyle: theme.entranceStyle,
  );
}

/// A dark (blueprint or laboratory) theme re-tuned for Light Mode: frosted
/// white surfaces, a soft border, dark slate text and the same accent hue.
FloorTheme _lightVersionOf(FloorTheme theme) {
  final accent = _darkenForLight(theme.accent);
  final secondary = _darkenForLight(theme.secondaryAccent);
  final top = _mix(const Color(0xFFF8FBFF), accent, 0.07);
  final bottom = _mix(const Color(0xFFEDF3FB), accent, 0.14);

  return FloorTheme(
    id: theme.id,
    gradient: [top, bottom],
    accent: accent,
    secondaryAccent: secondary,
    categoryColors: lightCategoryColors,
    corridorColor: const Color(0x8CFFFFFF),
    corridorArrowColor: accent.withValues(alpha: 0.8),
    roomStroke: const Color(0xFFFFFFFF),
    roomLabel: const Color(0xFF1E3350),
    mutedLabel: const Color(0xFF5B708B),
    badgeFill: const Color(0xFFFFFFFF),
    badgeText: accent,
    blockFill: const Color(0x33FFFFFF),
    blockStroke: const Color(0x66FFFFFF),
    amenityBackdrop: const Color(0xF2FFFFFF),
    amenityColor: accent,
    shadowColor: accent.withValues(alpha: 0.12),
    gridColor: accent.withValues(alpha: 0.1),
    roomFillOpacity: 1,
    roomRadius: theme.roomRadius,
    uppercaseLabels: theme.uppercaseLabels,
    blueprintOutlines: theme.blueprintOutlines,
    softShadow: theme.softShadow,
    backgroundStyle: theme.backgroundStyle,
    entranceStyle: theme.entranceStyle,
  );
}

/// Blueprint / industrial: dark steel blue, drafting grid, amber and orange.
const FloorTheme blueprintTheme = FloorTheme(
  id: 'blueprint',
  backgroundStyle: BackgroundStyle.blueprintGrid,
  gradient: [Color(0xFF0B1723), Color(0xFF13293D), Color(0xFF0B1723)],
  accent: Color(0xFFFFB020),
  secondaryAccent: Color(0xFFFF7A2F),
  categoryColors: darkCategoryColors,
  corridorColor: Color(0x1FA9C7E8),
  corridorArrowColor: Color(0x99FFB020),
  roomStroke: Color(0xB3D8E6F2),
  roomLabel: Color(0xFFEAF3FF),
  mutedLabel: Color(0xFFA9C0D6),
  badgeFill: Color(0xFFFFB020),
  badgeText: Color(0xFF06121F),
  blockFill: Color(0x1FFFFFFF),
  blockStroke: Color(0x40D8E6F2),
  amenityBackdrop: Color(0xCC0B1723),
  amenityColor: Color(0xFFFFD79A),
  shadowColor: Color(0x00000000),
  gridColor: Color(0x14A9C7E8),
  roomFillOpacity: 0.42,
  roomRadius: 1.6,
  uppercaseLabels: true,
  blueprintOutlines: true,
  entranceStyle: EntranceStyle.fadeFromEntrance,
);

/// Campus glass: the app's light, airy fake-glass language.
const FloorTheme campusGlassTheme = FloorTheme(
  id: 'campus_glass',
  backgroundStyle: BackgroundStyle.glassGradient,
  gradient: [Color(0xFFF7FBFF), Color(0xFFE9F2FB), Color(0xFFF3F8FE)],
  accent: Color(0xFF4F46E5),
  secondaryAccent: Color(0xFF0EA5A4),
  categoryColors: lightCategoryColors,
  corridorColor: Color(0x66DCE7F5),
  corridorArrowColor: Color(0xCC7C9FCB),
  roomStroke: Color(0xFFFFFFFF),
  roomLabel: Color(0xFF1E3350),
  mutedLabel: Color(0xFF5B708B),
  badgeFill: Color(0xFFFFFFFF),
  badgeText: Color(0xFF2B3E9E),
  blockFill: Color(0xFFE7ECF3),
  blockStroke: Color(0xFFD3DDEA),
  amenityBackdrop: Color(0xF2FFFFFF),
  amenityColor: Color(0xFF4F46E5),
  shadowColor: Color(0x14607896),
  roomFillOpacity: 1,
  roomRadius: 3.6,
  softShadow: true,
  entranceStyle: EntranceStyle.scaleFromCentre,
);

/// Main Building - 1st: "sunrise", warm cream to apricot, burnt-orange accent.
const FloorTheme mainSunriseTheme = FloorTheme(
  id: 'main_sunrise',
  backgroundStyle: BackgroundStyle.glassGradient,
  gradient: [Color(0xFFFFF3E0), Color(0xFFFFE0B2)],
  accent: Color(0xFFF4511E),
  secondaryAccent: Color(0xFF00897B),
  categoryColors: lightCategoryColors,
  corridorColor: Color(0x8CFFFFFF),
  corridorArrowColor: Color(0xCCB0563A),
  roomStroke: Color(0xFFFFFFFF),
  roomLabel: Color(0xFF243043),
  mutedLabel: Color(0xFF6B5140),
  badgeFill: Color(0xFFFFFFFF),
  badgeText: Color(0xFFF4511E),
  blockFill: Color(0x33FFFFFF),
  blockStroke: Color(0x66FFFFFF),
  amenityBackdrop: Color(0xF2FFFFFF),
  amenityColor: Color(0xFFF4511E),
  shadowColor: Color(0x1A8D6E63),
  roomFillOpacity: 1,
  roomRadius: 3.6,
  softShadow: true,
  entranceStyle: EntranceStyle.scaleFromCentre,
);

/// Main Building - 2nd: "mint", pale green to aqua, teal accent.
const FloorTheme mainMintTheme = FloorTheme(
  id: 'main_mint',
  backgroundStyle: BackgroundStyle.glassGradient,
  gradient: [Color(0xFFE0F7F1), Color(0xFFC8F0E6)],
  accent: Color(0xFF00A38C),
  secondaryAccent: Color(0xFFEF6C00),
  categoryColors: lightCategoryColors,
  corridorColor: Color(0x8CFFFFFF),
  corridorArrowColor: Color(0xCC00695C),
  roomStroke: Color(0xFFFFFFFF),
  roomLabel: Color(0xFF1F3B36),
  mutedLabel: Color(0xFF356A61),
  badgeFill: Color(0xFFFFFFFF),
  badgeText: Color(0xFF00A38C),
  blockFill: Color(0x33FFFFFF),
  blockStroke: Color(0x66FFFFFF),
  amenityBackdrop: Color(0xF2FFFFFF),
  amenityColor: Color(0xFF00A38C),
  shadowColor: Color(0x1A00695C),
  roomFillOpacity: 1,
  roomRadius: 3.6,
  softShadow: true,
  entranceStyle: EntranceStyle.scaleFromCentre,
);

/// Main Building - 3rd: "violet", lilac to lavender, deep purple accent.
const FloorTheme mainVioletTheme = FloorTheme(
  id: 'main_violet',
  backgroundStyle: BackgroundStyle.glassGradient,
  gradient: [Color(0xFFF3E5F5), Color(0xFFE1D5F7)],
  accent: Color(0xFF7E57C2),
  secondaryAccent: Color(0xFF00897B),
  categoryColors: lightCategoryColors,
  corridorColor: Color(0x8CFFFFFF),
  corridorArrowColor: Color(0xCC5E35B1),
  roomStroke: Color(0xFFFFFFFF),
  roomLabel: Color(0xFF2E2145),
  mutedLabel: Color(0xFF5B4B72),
  badgeFill: Color(0xFFFFFFFF),
  badgeText: Color(0xFF7E57C2),
  blockFill: Color(0x33FFFFFF),
  blockStroke: Color(0x66FFFFFF),
  amenityBackdrop: Color(0xF2FFFFFF),
  amenityColor: Color(0xFF7E57C2),
  shadowColor: Color(0x1A4527A0),
  roomFillOpacity: 1,
  roomRadius: 3.6,
  softShadow: true,
  entranceStyle: EntranceStyle.scaleFromCentre,
);

/// Main Building - 4th: "sky", pale cyan to blue, sky-blue accent.
const FloorTheme mainSkyTheme = FloorTheme(
  id: 'main_sky',
  backgroundStyle: BackgroundStyle.glassGradient,
  gradient: [Color(0xFFE1F5FE), Color(0xFFD6E6FF)],
  accent: Color(0xFF0288D1),
  secondaryAccent: Color(0xFF7E57C2),
  categoryColors: lightCategoryColors,
  corridorColor: Color(0x8CFFFFFF),
  corridorArrowColor: Color(0xCC0277BD),
  roomStroke: Color(0xFFFFFFFF),
  roomLabel: Color(0xFF17303F),
  mutedLabel: Color(0xFF3E5A70),
  badgeFill: Color(0xFFFFFFFF),
  badgeText: Color(0xFF0288D1),
  blockFill: Color(0x33FFFFFF),
  blockStroke: Color(0x66FFFFFF),
  amenityBackdrop: Color(0xF2FFFFFF),
  amenityColor: Color(0xFF0288D1),
  shadowColor: Color(0x1A01579B),
  roomFillOpacity: 1,
  roomRadius: 3.6,
  softShadow: true,
  entranceStyle: EntranceStyle.scaleFromCentre,
);

/// Laboratory Building - 1st: circuit dots on dark navy, cyan accent.
const FloorTheme labCircuitTheme = FloorTheme(
  id: 'lab_circuit',
  backgroundStyle: BackgroundStyle.circuitDots,
  gradient: [Color(0xFF0A1826), Color(0xFF0B1B2E), Color(0xFF0A1826)],
  accent: Color(0xFF26C6DA),
  secondaryAccent: Color(0xFFFFB300),
  categoryColors: darkCategoryColors,
  corridorColor: Color(0x2626C6DA),
  corridorArrowColor: Color(0xB3FFB300),
  roomStroke: Color(0xB3E0F7FA),
  roomLabel: Color(0xFFEAF6FF),
  mutedLabel: Color(0xFF93AEC2),
  badgeFill: Color(0xFF26C6DA),
  badgeText: Color(0xFF06121F),
  blockFill: Color(0x1FFFFFFF),
  blockStroke: Color(0x33FFFFFF),
  amenityBackdrop: Color(0xCC0B1B2E),
  amenityColor: Color(0xFF9BE7F0),
  gridColor: Color(0x3326C6DA),
  roomFillOpacity: 0.5,
  roomRadius: 2.2,
  uppercaseLabels: true,
  entranceStyle: EntranceStyle.slideFromSide,
);

/// Laboratory Building - 2nd: hexagon lattice on dark teal, green accent.
const FloorTheme labHexTheme = FloorTheme(
  id: 'lab_hex',
  backgroundStyle: BackgroundStyle.hexGrid,
  gradient: [Color(0xFF082222), Color(0xFF0A2A2A), Color(0xFF082222)],
  accent: Color(0xFF66BB6A),
  secondaryAccent: Color(0xFFFFD54F),
  categoryColors: darkCategoryColors,
  corridorColor: Color(0x2666BB6A),
  corridorArrowColor: Color(0xB3FFD54F),
  roomStroke: Color(0xB3E3F2E6),
  roomLabel: Color(0xFFEDFBF0),
  mutedLabel: Color(0xFF9CB6AB),
  badgeFill: Color(0xFF66BB6A),
  badgeText: Color(0xFF05201A),
  blockFill: Color(0x1FFFFFFF),
  blockStroke: Color(0x33FFFFFF),
  amenityBackdrop: Color(0xCC0A2A2A),
  amenityColor: Color(0xFFA5E8A8),
  gridColor: Color(0x2E66BB6A),
  roomFillOpacity: 0.5,
  roomRadius: 2.2,
  uppercaseLabels: true,
  entranceStyle: EntranceStyle.slideFromSide,
);

/// Laboratory Building - 3rd: scanlines on dark violet, magenta accent.
const FloorTheme labScanlineTheme = FloorTheme(
  id: 'lab_scanline',
  backgroundStyle: BackgroundStyle.scanlines,
  gradient: [Color(0xFF150C28), Color(0xFF1A1030), Color(0xFF150C28)],
  accent: Color(0xFFE040FB),
  secondaryAccent: Color(0xFF00E5FF),
  categoryColors: darkCategoryColors,
  corridorColor: Color(0x26E040FB),
  corridorArrowColor: Color(0xB300E5FF),
  roomStroke: Color(0xB3EFE4FA),
  roomLabel: Color(0xFFF4ECFF),
  mutedLabel: Color(0xFFB0A2C8),
  badgeFill: Color(0xFFE040FB),
  badgeText: Color(0xFF140A26),
  blockFill: Color(0x1FFFFFFF),
  blockStroke: Color(0x33FFFFFF),
  amenityBackdrop: Color(0xCC1A1030),
  amenityColor: Color(0xFFF0B6FF),
  gridColor: Color(0x26E040FB),
  roomFillOpacity: 0.5,
  roomRadius: 2.2,
  uppercaseLabels: true,
  entranceStyle: EntranceStyle.slideFromSide,
);

/// The nine floor themes. A floor references one of them from its own data, so
/// painting a new floor needs no theme work.
const List<FloorTheme> floorThemes = [
  blueprintTheme,
  campusGlassTheme,
  mainSunriseTheme,
  mainMintTheme,
  mainVioletTheme,
  mainSkyTheme,
  labCircuitTheme,
  labHexTheme,
  labScanlineTheme,
];

Room _room(
  String code,
  String name,
  double x,
  double y,
  double width,
  double height,
  RoomCategory category, {
  String? shortName,
  String? note,
  Color? fillColor,
  bool sub = false,
  List<RoomZone> zones = const [],
}) {
  return Room(
    code: code,
    name: name,
    shortName: shortName,
    rect: Rect.fromLTWH(x, y, width, height),
    category: category,
    note: note,
    fillColor: fillColor,
    isSubRoom: sub,
    zones: zones,
  );
}

RoomZone _zone(String label, double x, double y, double w, double h) =>
    RoomZone(label: label, rect: Rect.fromLTWH(x, y, w, h));

/// A small square centred on the printed spot.
Amenity _point(AmenityKind kind, double x, double y) =>
    Amenity(kind: kind, rect: Rect.fromLTWH(x - 2, y - 2, 4, 4));

Amenity _area(AmenityKind kind, double x, double y, double w, double h) =>
    Amenity(kind: kind, rect: Rect.fromLTWH(x, y, w, h));

/// Workshop - Ground Floor. 100 x 320 canvas units, 10 units of padding added
/// by the painter.
final FloorPlan workshopGroundFloor = FloorPlan(
  id: 'workshop_g',
  buildingId: 'workshop',
  buildingName: 'Workshop',
  floorLabel: 'Ground',
  badge: 'WORKSHOP - G',
  size: const Size(100, 320),
  theme: blueprintTheme,
  entrance: const Offset(55, 300),
  rooms: [
    _room(
      'WL07',
      'Material Testing Lab',
      0,
      0,
      40,
      40,
      RoomCategory.testing,
      shortName: 'Material Testing',
    ),
    _room(
      'WL08',
      'Concrete Technology Lab',
      0,
      40,
      40,
      35,
      RoomCategory.testing,
      shortName: 'Concrete Technology',
    ),
    _room(
      'WL09',
      'Turbo Machine Lab',
      0,
      75,
      40,
      50,
      RoomCategory.lab,
      shortName: 'Turbo Machine',
    ),
    _room(
      'WL10',
      'Machine Shop',
      0,
      125,
      40,
      40,
      RoomCategory.lab,
      shortName: 'Machine Shop',
      note: 'Shown on wall map',
    ),
    _room(
      'W001',
      'Common Workshop',
      0,
      165,
      40,
      105,
      RoomCategory.workshop,
      shortName: 'Common Workshop',
      zones: [
        _zone('Fitting', 0, 165, 40, 35),
        _zone('Welding', 0, 200, 40, 35),
        _zone('Carpentry', 0, 235, 40, 35),
      ],
    ),
    _room(
      'WL01A',
      'Store Room',
      0,
      270,
      40,
      30,
      RoomCategory.storage,
      shortName: 'Store Room',
    ),
    _room(
      'WL06',
      'Fluid Mechanics Lab',
      55,
      0,
      45,
      50,
      RoomCategory.lab,
      shortName: 'Fluid Mechanics',
    ),
    _room(
      'WL05',
      'Transportation Engineering Lab',
      55,
      50,
      45,
      50,
      RoomCategory.lab,
      shortName: 'Transportation Engineering',
    ),
    _room(
      'WL04',
      'Heat Transfer Lab',
      55,
      100,
      45,
      40,
      RoomCategory.lab,
      shortName: 'Heat Transfer',
    ),
    _room(
      'WL03',
      'Thermal Engineering Lab',
      55,
      140,
      45,
      50,
      RoomCategory.lab,
      shortName: 'Thermal Engineering',
    ),
    _room(
      'WL02',
      'Instructional Area',
      55,
      190,
      45,
      40,
      RoomCategory.instructional,
      shortName: 'Instructional Area',
    ),
    _room(
      'WL01',
      'Dynamics of Machinery Lab',
      55,
      230,
      45,
      50,
      RoomCategory.lab,
      shortName: 'Dynamics of Machinery',
    ),
    _room(
      'W001A',
      'Workshop Superintendent Office',
      72,
      280,
      28,
      20,
      RoomCategory.office,
      shortName: 'Superintendent Office',
    ),
  ],
  amenities: [
    _point(AmenityKind.drinkingWater, 56, 118),
    _point(AmenityKind.fireExtinguisher, 38, 190),
    _point(AmenityKind.fireExtinguisher, 56, 170),
    _area(AmenityKind.ramp, 72, 300, 16, 20),
  ],
  corridors: [
    Corridor(
      points: [Offset(47.5, 300), Offset(47.5, 0)],
      width: 15,
      arrows: 4,
    ),
  ],
  blocks: [
    MapBlock(
      label: 'CANOPY',
      rect: Rect.fromLTWH(38, 300, 32, 20),
      outlined: true,
    ),
  ],
  labels: [MapLabel('EXIT', Offset(47.5, 7), kind: SignKind.exit)],
);

/// Main Building - Ground Floor. 100 x 136 canvas units.
final FloorPlan mainBuildingGroundFloor = FloorPlan(
  id: 'main_g',
  buildingId: 'main',
  buildingName: 'Main Building',
  floorLabel: 'Ground',
  badge: 'MAIN - G',
  size: const Size(100, 136),
  theme: campusGlassTheme,
  entrance: const Offset(71, 106),
  rooms: [
    _room(
      'M111A',
      'College Canteen',
      53,
      4,
      21,
      24,
      RoomCategory.canteen,
      shortName: 'College Canteen',
    ),
    _room(
      'Reserved for staff',
      'Reserved for staff',
      60,
      22,
      14,
      6,
      RoomCategory.office,
      sub: true,
    ),
    _room(
      'M111C',
      'College Canteen',
      38,
      11,
      11,
      15,
      RoomCategory.canteen,
      shortName: 'College Canteen',
    ),
    _room(
      'M111D',
      "Gent's Toilet",
      42,
      11,
      7,
      5,
      RoomCategory.washroom,
      shortName: "Gent's Toilet",
    ),
    _room(
      'M111E',
      'Maintenance Room',
      35,
      27,
      13,
      8,
      RoomCategory.utility,
      shortName: 'Maintenance',
    ),
    _room(
      'M110A',
      'Seminar Hall',
      74,
      6,
      26,
      16,
      RoomCategory.hall,
      shortName: 'Seminar Hall',
    ),
    _room(
      'M110D',
      'Equal Opportunity Cell',
      79,
      21,
      5,
      7,
      RoomCategory.office,
      shortName: 'Equal Opportunity',
    ),
    _room(
      'M110',
      'Examination Control Office',
      84,
      21,
      15,
      13,
      RoomCategory.office,
      shortName: 'Exam Control',
    ),
    _room(
      'M109',
      'CAD CAM Laboratory',
      78,
      34,
      20,
      21,
      RoomCategory.lab,
      shortName: 'CAD CAM Lab',
    ),
    _room(
      'M108',
      'Metallurgy Laboratory',
      78,
      55,
      20,
      8,
      RoomCategory.lab,
      shortName: 'Metallurgy Lab',
    ),
    _room('HOD Mech', 'HOD Mech', 93, 60, 5, 3, RoomCategory.office, sub: true),
    _room(
      'M107',
      'Seminar Hall',
      77,
      63,
      20,
      18,
      RoomCategory.hall,
      shortName: 'Seminar Hall',
    ),
    _room(
      'Central Store',
      'Central Store',
      77,
      81,
      10,
      5,
      RoomCategory.storage,
      shortName: 'Central Store',
    ),
    _room(
      'Pantry',
      'Pantry',
      87,
      81,
      4,
      5,
      RoomCategory.utility,
      shortName: 'Pantry',
    ),
    _room(
      'M106',
      'College Office',
      77,
      86,
      13,
      25,
      RoomCategory.office,
      shortName: 'College Office',
    ),
    _room(
      'Registrar Cabin',
      'Registrar Cabin',
      78,
      86,
      6,
      4,
      RoomCategory.office,
      sub: true,
    ),
    _room(
      'M102',
      "Principal's Cabin / Board Room",
      79,
      115,
      11,
      12,
      RoomCategory.office,
      shortName: "Principal's Cabin",
    ),
    _room(
      'M103',
      "Gent's Staff Toilet",
      90,
      117,
      3,
      5,
      RoomCategory.washroom,
      shortName: "Gent's Staff Toilet",
    ),
    _room(
      'M104',
      "Ladie's Staff Toilet",
      93,
      117,
      4,
      5,
      RoomCategory.washroom,
      shortName: "Ladie's Staff Toilet",
    ),
    _room(
      'M102A',
      'Meeting Hall',
      60,
      116,
      19,
      10,
      RoomCategory.hall,
      shortName: 'Meeting Hall',
    ),
    _room(
      'M113',
      'Secretary and Treasurer (GES) Cabin',
      60,
      91,
      12,
      11,
      RoomCategory.office,
      shortName: 'GES Cabin',
    ),
    _room(
      'M112B',
      "Establishment Director's Cabin",
      60,
      82,
      6,
      9,
      RoomCategory.office,
      shortName: 'Establishment Director',
    ),
    _room(
      'M112A',
      "Project Director's Cabin",
      66,
      82,
      6,
      9,
      RoomCategory.office,
      shortName: 'Project Director',
    ),
    _room(
      'Reception',
      'Reception',
      67,
      102,
      4,
      4,
      RoomCategory.office,
      shortName: 'Reception',
    ),
    _room(
      'Entrance Porch',
      'Entrance Porch',
      53,
      102,
      19,
      9,
      RoomCategory.openArea,
      shortName: 'Entrance Porch',
    ),
  ],
  amenities: [
    _point(AmenityKind.lift, 44, 23),
    _point(AmenityKind.lift, 50, 121),
    _area(AmenityKind.stairs, 38, 103, 15, 12),
    _area(AmenityKind.stairsUpDown, 53, 123, 7, 6),
    _area(AmenityKind.ramp, 48, 0, 5, 4),
    _point(AmenityKind.drinkingWater, 89, 111),
  ],
  corridors: [
    Corridor(
      points: [Offset(51, 4), Offset(51, 31), Offset(75, 31)],
      width: 5,
      arrows: 2,
    ),
    Corridor(
      points: [Offset(75, 31), Offset(75, 111), Offset(54, 111)],
      width: 5,
      arrows: 2,
    ),
    Corridor(
      points: [Offset(54, 111), Offset(54, 131)],
      width: 5,
      arrows: 0,
      endArrow: true,
      endLabel: 'Towards Laboratory Building',
    ),
  ],
  blocks: [MapBlock(label: 'STAGE', rect: Rect.fromLTWH(48, 35, 24, 47))],
  youAreHere: const YouAreHereMarker(
    label: 'Notice board',
    position: Offset(74, 31),
  ),
);

// ---------------------------------------------------------------------------
// Main Building - upper floors
// ---------------------------------------------------------------------------

/// The eighteen shared slots of the main building's upper-floor template, in
/// canvas units. Floors 2, 3 and 4 all use this footprint; only the room in
/// each slot differs.
const Map<String, Rect> _mainTemplateSlots = {
  'S1': Rect.fromLTWH(2, 8, 14, 30),
  'S2': Rect.fromLTWH(16, 8, 14, 30),
  'S3': Rect.fromLTWH(30, 8, 15, 30),
  'S4': Rect.fromLTWH(45, 8, 15, 30),
  'S5': Rect.fromLTWH(60, 8, 15, 30),
  'S6': Rect.fromLTWH(75, 8, 15, 30),
  'S7': Rect.fromLTWH(90, 6, 18, 32),
  'S8': Rect.fromLTWH(108, 14, 24, 24),
  'S9': Rect.fromLTWH(132, 14, 25, 24),
  'R1': Rect.fromLTWH(165, 11, 22, 27),
  'R2': Rect.fromLTWH(166, 38, 24, 25),
  'RT': Rect.fromLTWH(170, 0, 17, 11),
  'SEM': Rect.fromLTWH(0, 46, 30, 23),
  'GCR': Rect.fromLTWH(8, 69, 16, 13),
  'LT': Rect.fromLTWH(8, 83, 13, 12),
  'STORE': Rect.fromLTWH(21, 87, 7, 8),
  'C1': Rect.fromLTWH(109, 45, 33, 19),
  'C2': Rect.fromLTWH(142, 44, 17, 30),
};

/// One slot of [_mainTemplateSlots] together with the room printed in it.
class _Slot {
  const _Slot(
    this.slot,
    this.code,
    this.name,
    this.category, {
    this.shortName,
    this.note,
  });

  final String slot;
  final String code;
  final String name;
  final RoomCategory category;
  final String? shortName;
  final String? note;
}

const List<Amenity> _mainTemplateAmenities = [
  Amenity(kind: AmenityKind.lift, rect: Rect.fromLTWH(21, 83, 7, 4)),
  Amenity(kind: AmenityKind.lift, rect: Rect.fromLTWH(174, 75, 6, 5)),
  Amenity(kind: AmenityKind.stairs, rect: Rect.fromLTWH(29, 83, 11, 9)),
  Amenity(kind: AmenityKind.landing, rect: Rect.fromLTWH(29, 92, 11, 8)),
  Amenity(kind: AmenityKind.stairs, rect: Rect.fromLTWH(179, 62, 10, 12)),
  Amenity(kind: AmenityKind.drinkingWater, rect: Rect.fromLTWH(157, 10, 4, 4)),
];

const List<Corridor> _mainTemplateCorridors = [
  Corridor(
    points: [Offset(118, 42), Offset(36, 42), Offset(36, 95)],
    width: 5,
    arrows: 3,
  ),
  Corridor(
    points: [
      Offset(122, 42),
      Offset(161, 42),
      Offset(161, 70),
      Offset(176, 70),
    ],
    width: 5,
    arrows: 3,
  ),
  Corridor(points: [Offset(161, 10), Offset(161, 70)], width: 5, arrows: 2),
];

/// "Towards Exit" sits on each horizontal run, halfway along it.
const List<MapLabel> _mainTemplateLabels = [
  MapLabel('Towards Exit', Offset(77, 42)),
  MapLabel('Towards Exit', Offset(141.5, 42)),
];

const List<MapArrow> _mainTemplateArrows = [
  MapArrow('Towards Laboratory Building', Offset(190, 71)),
];

/// Builds one upper floor of the main building from the shared template.
///
/// This is the single helper the brief asks for: floors 2, 3 and 4 pass their
/// own room names, and the geometry, amenities and corridors stay identical.
FloorPlan _mainTemplateFloor({
  required String id,
  required String floorLabel,
  required String badge,
  required FloorTheme theme,
  required List<_Slot> slots,
  List<Room> extras = const [],
}) {
  final rooms = <Room>[];
  for (final slot in slots) {
    final rect = _mainTemplateSlots[slot.slot]!;
    rooms.add(
      _room(
        slot.code,
        slot.name,
        rect.left,
        rect.top,
        rect.width,
        rect.height,
        slot.category,
        shortName: slot.shortName,
        note: slot.note,
      ),
    );
  }
  rooms.addAll(extras);

  return FloorPlan(
    id: id,
    buildingId: 'main',
    buildingName: 'Main Building',
    floorLabel: floorLabel,
    badge: badge,
    size: const Size(200, 100),
    theme: theme,
    rooms: rooms,
    amenities: _mainTemplateAmenities,
    corridors: _mainTemplateCorridors,
    labels: _mainTemplateLabels,
    arrows: _mainTemplateArrows,
    youAreHere: const YouAreHereMarker(
      label: 'Notice board',
      position: Offset(170, 66),
    ),
  );
}

/// Main Building - 1st Floor. Its own layout: the electrical laboratories.
final FloorPlan mainBuildingFirstFloor = FloorPlan(
  id: 'main_1',
  buildingId: 'main',
  buildingName: 'Main Building',
  floorLabel: '1st',
  badge: 'MAIN - 1',
  size: const Size(200, 100),
  theme: mainSunriseTheme,
  rooms: [
    _room('M211A', 'Drawing Hall', 2, 3, 25, 39, RoomCategory.hall),
    _room('Faculty Room', 'Faculty Room', 27, 3, 8, 30, RoomCategory.faculty),
    _room('M210', 'MATLAB', 35, 3, 16, 30, RoomCategory.lab),
    _room(
      'M209A',
      'PLC and SCADA Laboratory',
      51,
      3,
      15,
      30,
      RoomCategory.lab,
      shortName: 'PLC and SCADA',
    ),
    _room(
      'M208B',
      'Electrical Machines Laboratory II',
      66,
      3,
      16,
      30,
      RoomCategory.lab,
      shortName: 'Electrical Machines II',
    ),
    _room(
      'M208A',
      'Electrical Machines and Technology Laboratory',
      82,
      3,
      15,
      30,
      RoomCategory.lab,
      shortName: 'Electrical Machines',
    ),
    _room(
      'M207',
      'High Voltage Laboratory',
      97,
      3,
      10,
      30,
      RoomCategory.lab,
      shortName: 'High Voltage',
    ),
    // The cabin stands inside the M206 footprint, so it is declared a
    // sub-block and painted on top of the lab.
    _room(
      'High Voltage Transformer Cabin',
      'High Voltage Transformer Cabin',
      107,
      3,
      9,
      12,
      RoomCategory.utility,
      shortName: 'HV Transformer Cabin',
      sub: true,
    ),
    _room(
      'M206',
      'Industrial Drive Lab',
      107,
      12,
      23,
      21,
      RoomCategory.lab,
      shortName: 'Industrial Drive',
    ),
    _room('M205A', 'Class Room', 130, 12, 33, 21, RoomCategory.classroom),
    _room('M202', 'Class Room', 170, 10, 21, 27, RoomCategory.classroom),
    _room('M201', 'Class Room', 172, 37, 21, 24, RoomCategory.classroom),
    _room('M204', "Gent's Toilet", 174, 0, 14, 10, RoomCategory.washroom),
    _room(
      'M212A',
      'Switchgear Protection Laboratory',
      1,
      42,
      33,
      16,
      RoomCategory.lab,
      shortName: 'Switchgear Protection',
    ),
    _room('M212B', 'Tutorial Room', 1, 58, 33, 8, RoomCategory.tutorial),
    _room('M219', 'Open Terrace', 0, 66, 10, 14, RoomCategory.openArea),
    _room('M213', 'HOD Electrical', 10, 66, 18, 14, RoomCategory.office),
    _room('M214', "Ladie's Toilet", 9, 80, 23, 14, RoomCategory.washroom),
    _room('M215', 'Class Room', 116, 43, 32, 18, RoomCategory.classroom),
    _room('M216', 'Class Room', 148, 43, 17, 29, RoomCategory.classroom),
    _room(
      'Open Terrace',
      'Open Terrace',
      149,
      72,
      25,
      23,
      RoomCategory.openArea,
    ),
  ],
  amenities: [
    _area(AmenityKind.lift, 27, 80, 5, 5),
    _area(AmenityKind.stairs, 33, 81, 11, 9),
    _area(AmenityKind.landing, 33, 90, 11, 9),
    _area(AmenityKind.stairs, 183, 60, 9, 11),
    _area(AmenityKind.lift, 178, 72, 6, 4),
    _point(AmenityKind.drinkingWater, 166, 14),
  ],
  corridors: [
    Corridor(
      points: [Offset(100, 38), Offset(39, 38), Offset(39, 98)],
      width: 5,
      arrows: 3,
    ),
    Corridor(
      points: [
        Offset(118, 38),
        Offset(164, 38),
        Offset(164, 62),
        Offset(180, 62),
      ],
      width: 5,
      arrows: 3,
    ),
    Corridor(points: [Offset(168, 12), Offset(168, 62)], width: 5, arrows: 2),
  ],
  arrows: const [MapArrow('Towards Laboratory Building', Offset(190, 66))],
  youAreHere: const YouAreHereMarker(
    label: 'Notice board',
    position: Offset(175, 64),
  ),
);

/// Main Building - 2nd Floor.
final FloorPlan mainBuildingSecondFloor = _mainTemplateFloor(
  id: 'main_2',
  floorLabel: '2nd',
  badge: 'MAIN - 2',
  theme: mainMintTheme,
  slots: const [
    _Slot('S1', 'M311', 'Class Room', RoomCategory.classroom),
    _Slot('S2', 'M310', 'Class Room', RoomCategory.classroom),
    _Slot(
      'S3',
      'M310A',
      'Electronics and Instrumentation Laboratory',
      RoomCategory.lab,
      shortName: 'Electronics & Instrumentation',
    ),
    _Slot('S4', 'M309', 'Class Room', RoomCategory.classroom),
    _Slot('S5', 'M308', 'Class Room', RoomCategory.classroom),
    _Slot(
      'S6',
      'M307',
      'Basic Electrical Engineering Laboratory',
      RoomCategory.lab,
      shortName: 'Basic Electrical Engg.',
    ),
    _Slot('S7', 'M306', 'Class Room', RoomCategory.classroom),
    _Slot('S8', 'M305', 'Class Room', RoomCategory.classroom),
    _Slot('S9', 'M304A', 'Class Room', RoomCategory.classroom),
    _Slot('R1', 'M302', 'Computer Laboratory', RoomCategory.lab),
    _Slot(
      'R2',
      'M301A',
      'Micro Processor and Micro Controller Laboratory',
      RoomCategory.lab,
      shortName: 'Micro Processor & Controller',
    ),
    _Slot('RT', 'M303', "Gent's Toilet", RoomCategory.washroom),
    _Slot('SEM', 'M313', 'Seminar Hall', RoomCategory.hall),
    _Slot('GCR', 'M314', 'Girls Common Room', RoomCategory.commonRoom),
    _Slot('LT', 'M315', "Ladie's Toilet", RoomCategory.washroom),
    _Slot('STORE', 'Store Room', 'Store Room', RoomCategory.storage),
    _Slot('C1', 'M317', 'Class Room', RoomCategory.classroom),
    _Slot('C2', 'M318', 'Hardware Laboratory', RoomCategory.lab),
  ],
);

/// Main Building - 3rd Floor.
final FloorPlan mainBuildingThirdFloor = _mainTemplateFloor(
  id: 'main_3',
  floorLabel: '3rd',
  badge: 'MAIN - 3',
  theme: mainVioletTheme,
  slots: const [
    _Slot('S1', 'M412', 'Class Room', RoomCategory.classroom),
    _Slot('S2', 'M411', 'Class Room', RoomCategory.classroom),
    _Slot(
      'S3',
      'M410',
      'EDC and Mechatronics Laboratory',
      RoomCategory.lab,
      shortName: 'EDC and Mechatronics',
    ),
    _Slot('S4', 'M409', 'Class Room', RoomCategory.classroom),
    _Slot('S5', 'M408', 'Class Room', RoomCategory.classroom),
    _Slot(
      'S6',
      'M407',
      'Communication Laboratory',
      RoomCategory.lab,
      shortName: 'Communication Lab',
    ),
    _Slot('S7', 'M406', 'Class Room', RoomCategory.classroom),
    _Slot('S8', 'M405', 'Class Room', RoomCategory.classroom),
    _Slot('S9', 'M404', 'Class Room', RoomCategory.classroom),
    _Slot(
      'R1',
      'M402A',
      'Power Electronics and PCB Laboratory',
      RoomCategory.lab,
      shortName: 'Power Electronics & PCB',
    ),
    _Slot('R2', 'M401', 'VLSI Laboratory', RoomCategory.lab),
    _Slot('RT', 'M403', "Gent's Toilet", RoomCategory.washroom),
    _Slot('SEM', 'M413', 'Seminar Hall', RoomCategory.hall),
    _Slot('GCR', 'M414', 'Girls Common Room', RoomCategory.commonRoom),
    _Slot('LT', 'M415', "Ladie's Toilet", RoomCategory.washroom),
    _Slot('STORE', 'Store Room', 'Store Room', RoomCategory.storage),
    _Slot('C1', 'M417A', 'Class Room', RoomCategory.classroom),
    _Slot(
      'C2',
      'M418A',
      'Class Room',
      RoomCategory.classroom,
      note: 'Drawn blue on the wall map',
    ),
  ],
  extras: [
    _room('M419', 'Central Store', 190, 62, 5, 12, RoomCategory.storage),
    _room(
      'HOD E&TC',
      'HOD E&TC',
      165,
      11,
      5,
      6,
      RoomCategory.office,
      sub: true,
    ),
  ],
);

/// Main Building - 4th Floor.
final FloorPlan mainBuildingFourthFloor = _mainTemplateFloor(
  id: 'main_4',
  floorLabel: '4th',
  badge: 'MAIN - 4',
  theme: mainSkyTheme,
  slots: const [
    _Slot('S1', 'M512', 'Class Room', RoomCategory.classroom),
    _Slot('S2', 'M511', 'Class Room', RoomCategory.classroom),
    _Slot('S3', 'M510', 'Tutorial Room (ME E&TC)', RoomCategory.tutorial),
    _Slot('S4', 'M509', 'Class Room', RoomCategory.classroom),
    _Slot('S5', 'M508', 'Class Room', RoomCategory.classroom),
    _Slot('S6', 'M507A', 'Tutorial Room', RoomCategory.tutorial),
    _Slot('S7', 'M506', 'Class Room', RoomCategory.classroom),
    _Slot('S8', 'M505', 'Class Room', RoomCategory.classroom),
    _Slot('S9', 'M504', 'Class Room', RoomCategory.classroom),
    _Slot(
      'R1',
      'M502A',
      'Project Laboratory',
      RoomCategory.lab,
      shortName: 'Project Lab',
    ),
    _Slot(
      'R2',
      'M501',
      'Design Laboratory',
      RoomCategory.lab,
      shortName: 'Design Lab',
    ),
    _Slot('RT', 'M503', "Gent's Toilet", RoomCategory.washroom),
    _Slot('SEM', 'M513', 'Seminar Hall', RoomCategory.hall),
    _Slot(
      'GCR',
      'M514',
      'E-Cell / Innovation Cell',
      RoomCategory.commonRoom,
      shortName: 'E-Cell / Innovation',
    ),
    _Slot('LT', 'M515', "Ladie's Toilet", RoomCategory.washroom),
    _Slot('STORE', 'Store Room', 'Store Room', RoomCategory.storage),
    _Slot('C1', 'M517A', 'Class Room', RoomCategory.classroom),
    _Slot(
      'C2',
      'M518A',
      'Class Room',
      RoomCategory.classroom,
      note: 'Drawn blue on the wall map',
    ),
  ],
  extras: [
    _room('M519', 'Stationary Store', 190, 62, 5, 12, RoomCategory.storage),
  ],
);

// ---------------------------------------------------------------------------
// Laboratory Building
// ---------------------------------------------------------------------------

/// The two wall-map fills the brief names outright, for the rooms whose
/// printed colour differs from their category: the red server and HOD cabins,
/// and the green T&P office.
const Color _mapRed = Color(0xFFE74C3C);
const Color _mapGreen = Color(0xFF43A047);

/// Laboratory Building - 1st Floor. A narrow vertical strip.
final FloorPlan laboratoryFirstFloor = FloorPlan(
  id: 'lab_1',
  buildingId: 'lab',
  buildingName: 'Laboratory Building',
  floorLabel: '1st',
  badge: 'LAB - 1',
  size: const Size(60, 240),
  theme: labCircuitTheme,
  rooms: [
    _room('L204', 'Computer Centre', 2, 3, 43, 54, RoomCategory.computerCentre),
    _room('L204A', 'Programming Lab', 1, 57, 31, 47, RoomCategory.lab),
    _room(
      'Server Room',
      'Server Room',
      17,
      58,
      15,
      15,
      RoomCategory.utility,
      fillColor: _mapRed,
      sub: true,
    ),
    _room(
      'L204B',
      'HOD Computer',
      17,
      90,
      15,
      14,
      RoomCategory.office,
      fillColor: _mapRed,
      note: 'Listed as Faculty Room',
      sub: true,
    ),
    _room('L201A', 'Network Lab', 0, 121, 32, 35, RoomCategory.lab),
    _room(
      'L201B',
      'HOD MCA',
      0,
      156,
      32,
      17,
      RoomCategory.office,
      note: 'Listed as Faculty Room',
    ),
    _room('L202A', 'Language Lab', 0, 173, 24, 66, RoomCategory.lab),
    _room('L202B', 'Programming Lab', 24, 173, 24, 66, RoomCategory.lab),
    _room('L203', 'Faculty Room', 46, 104, 13, 21, RoomCategory.faculty),
  ],
  amenities: [_area(AmenityKind.stairs, 11, 105, 10, 16)],
  corridors: [
    // The corridor is a rectangle, so it is drawn as one wide band; the two
    // zero-width runs below contribute this floor's direction arrows.
    Corridor(
      points: [Offset(39.5, 74), Offset(39.5, 173)],
      width: 13,
      arrows: 0,
    ),
    Corridor(
      points: [Offset(40, 76), Offset(40, 112)],
      width: 0,
      arrows: 0,
      endArrow: true,
    ),
    Corridor(
      points: [Offset(40, 172), Offset(40, 118)],
      width: 0,
      arrows: 0,
      endArrow: true,
    ),
  ],
  blocks: [
    MapBlock(
      label: '',
      rect: Rect.fromLTWH(32, 57, 13, 17),
      category: RoomCategory.computerCentre,
    ),
  ],
  labels: const [MapLabel('Towards Exit', Offset(40, 166))],
  arrows: const [
    MapArrow('Towards Main Building', Offset(-2, 112), pointsRight: false),
  ],
  youAreHere: const YouAreHereMarker(
    label: 'Notice board',
    position: Offset(28, 108),
  ),
);

/// Laboratory Building - 2nd Floor.
final FloorPlan laboratorySecondFloor = FloorPlan(
  id: 'lab_2',
  buildingId: 'lab',
  buildingName: 'Laboratory Building',
  floorLabel: '2nd',
  badge: 'LAB - 2',
  size: const Size(60, 280),
  theme: labHexTheme,
  rooms: [
    _room('L303C', 'Software Lab', 2, 0, 54, 33, RoomCategory.lab),
    _room('L303B', 'Project Lab (HPC)', 2, 33, 54, 37, RoomCategory.lab),
    _room('L303A', 'Software Lab', 2, 70, 37, 54, RoomCategory.lab),
    _room('L303E', 'Faculty Room', 47, 88, 9, 17, RoomCategory.faculty),
    _room('L303D', 'Faculty Room', 47, 105, 9, 19, RoomCategory.faculty),
    _room('L301', 'Faculty Room', 47, 145, 9, 22, RoomCategory.faculty),
    _room(
      'Instructional Area',
      'Instructional Area',
      47,
      168,
      9,
      34,
      RoomCategory.instructional,
      shortName: 'Instructional',
    ),
    _room('L302C', 'Physics Lab', 1, 144, 38, 40, RoomCategory.lab),
    _room('Dark Room', 'Dark Room', 1, 184, 38, 20, RoomCategory.lab),
    _room(
      'L302B',
      'Environmental Science Lab',
      1,
      203,
      55,
      37,
      RoomCategory.lab,
      shortName: 'Environmental Science',
    ),
    _room(
      'L302A',
      'Chemistry Lab',
      0,
      240,
      56,
      40,
      RoomCategory.lab,
      note: 'Wall map labels this room L302B; the room list says L302A',
    ),
  ],
  amenities: [_area(AmenityKind.stairs, 13, 124, 25, 20)],
  corridors: [
    Corridor(points: [Offset(43, 88), Offset(43, 204)], width: 8, arrows: 0),
    Corridor(
      points: [Offset(43, 90), Offset(43, 126)],
      width: 0,
      arrows: 0,
      endArrow: true,
    ),
    Corridor(
      points: [Offset(43, 202), Offset(43, 144)],
      width: 0,
      arrows: 0,
      endArrow: true,
    ),
  ],
  blocks: [
    MapBlock(
      label: '',
      rect: Rect.fromLTWH(39, 70, 17, 18),
      category: RoomCategory.lab,
    ),
  ],
  labels: const [MapLabel('Towards Exit', Offset(43, 196))],
  arrows: const [
    MapArrow('Towards Main Building', Offset(-2, 126), pointsRight: false),
  ],
  youAreHere: const YouAreHereMarker(
    label: 'Notice board',
    position: Offset(35, 128),
  ),
);

/// Laboratory Building - 3rd Floor.
final FloorPlan laboratoryThirdFloor = FloorPlan(
  id: 'lab_3',
  buildingId: 'lab',
  buildingName: 'Laboratory Building',
  floorLabel: '3rd',
  badge: 'LAB - 3',
  size: const Size(50, 230),
  theme: labScanlineTheme,
  rooms: [
    _room('L402A', 'Software Lab', 0, 0, 43, 30, RoomCategory.lab),
    _room('L402B', 'Software Lab (DB)', 0, 30, 43, 29, RoomCategory.lab),
    _room('L402C', 'Software Lab', 0, 59, 43, 30, RoomCategory.lab),
    _room(
      'L402D',
      'T&P Office',
      0,
      89,
      43,
      16,
      RoomCategory.office,
      shortName: 'T&P Office',
      fillColor: _mapGreen,
    ),
    _room('Passage', 'Passage', 25, 105, 18, 17, RoomCategory.openArea),
    _room(
      'L401A',
      'Sir M.S. Gosavi Seminar Hall',
      1,
      122,
      42,
      102,
      RoomCategory.hall,
      shortName: 'Gosavi Seminar Hall',
    ),
  ],
  amenities: [_area(AmenityKind.stairs, 11, 106, 14, 17)],
  arrows: const [
    MapArrow('Towards Main Building', Offset(-2, 110), pointsRight: false),
  ],
  youAreHere: const YouAreHereMarker(
    label: 'Notice board',
    position: Offset(28, 108),
  ),
);

/// Every floor the map offers. Only data is needed to add another one.
final List<FloorPlan> floorPlans = List.unmodifiable([
  workshopGroundFloor,
  mainBuildingGroundFloor,
  mainBuildingFirstFloor,
  mainBuildingSecondFloor,
  mainBuildingThirdFloor,
  mainBuildingFourthFloor,
  laboratoryFirstFloor,
  laboratorySecondFloor,
  laboratoryThirdFloor,
]);
