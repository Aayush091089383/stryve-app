import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../utils/glass_container.dart';
import '../utils/motion.dart';
import 'floor_data.dart';
import 'floor_models.dart';
import 'floor_painter.dart';

/// Digital floor maps for the campus, reached from Home's Campus Map card.
///
/// Every floor is a [FloorPlan] data object in `floor_data.dart`: the picker,
/// the painter, the search and the room list all read from that list, so a new
/// floor needs data only.
class CampusMapPage extends StatefulWidget {
  const CampusMapPage({super.key, this.plans});

  /// Floors to show. Defaults to [floorPlans]; tests may pass their own list.
  final List<FloorPlan>? plans;

  @override
  State<CampusMapPage> createState() => _CampusMapPageState();
}

class _CampusMapPageState extends State<CampusMapPage>
    with TickerProviderStateMixin {
  static const double _padding = kFloorMapPadding;
  static const double _focusScale = 2.4;
  static const double _detailZoom = 1.45;

  late final List<FloorPlan> _plans = widget.plans ?? floorPlans;
  late final List<BuildingGroup> _buildings = groupByBuilding(_plans);

  late FloorPlan _plan;
  late String _buildingId;

  /// The floor last visited in each building, so returning to a building
  /// resumes where the visitor left off.
  final Map<String, String> _lastFloorByBuilding = <String, String>{};

  final TransformationController _transform = TransformationController();
  final TextEditingController _search = TextEditingController();
  final Map<String, FloorArtwork> _artworks = <String, FloorArtwork>{};

  late final AnimationController _entrance;
  late final AnimationController _camera;
  Matrix4Tween? _cameraTween;

  String? _selectedCode;
  String? _highlightedCode;
  bool _detailVisible = false;
  bool _resultsOpen = false;
  bool _reducedMotion = false;
  String _query = '';
  double? _pixelsPerUnit;
  Size? _viewport;

  /// Where the fitted plan starts inside the viewport, so room taps and the
  /// focus animation land on the map even when it is centred with margins.
  Offset _mapOrigin = Offset.zero;

  /// The app's brightness, cached so the painters, chips and sheets can be
  /// built without threading a `Theme.of` call through every helper.
  Brightness _brightness = Brightness.light;

  @override
  void initState() {
    super.initState();
    _plan = _plans.first;
    _buildingId = _plan.buildingId;
    _lastFloorByBuilding[_buildingId] = _plan.id;
    _entrance = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
    )..forward();
    _camera = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    )..addListener(_onCameraTick);
    _transform.addListener(_onTransformChanged);
    _search.addListener(_onQueryChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = isMotionReduced(context);
    if (_reducedMotion && _entrance.value < 1) _entrance.value = 1;

    // A theme switch changes every cached picture, path colour and label
    // colour, so the artwork is rebuilt once for the new brightness instead of
    // being repainted into the old look.
    final brightness = Theme.of(context).brightness;
    if (brightness != _brightness || _artworks.isEmpty) {
      _brightness = brightness;
      for (final artwork in _artworks.values) {
        artwork.dispose();
      }
      _artworks.clear();
    }
  }

  @override
  void dispose() {
    _camera
      ..removeListener(_onCameraTick)
      ..dispose();
    _entrance.dispose();
    _transform
      ..removeListener(_onTransformChanged)
      ..dispose();
    _search
      ..removeListener(_onQueryChanged)
      ..dispose();
    for (final artwork in _artworks.values) {
      artwork.dispose();
    }
    _artworks.clear();
    super.dispose();
  }

  bool get _showResults => _resultsOpen && _query.trim().isNotEmpty;

  /// The open floor's theme, tuned for the app's current brightness.
  FloorTheme get _theme => floorThemeFor(_plan.theme, _brightness);

  /// One cached artwork per floor for the current brightness. Switching theme
  /// disposes and rebuilds them in [didChangeDependencies].
  FloorArtwork _artworkFor(FloorPlan plan) => _artworks.putIfAbsent(
    plan.id,
    () => FloorArtwork(plan, theme: floorThemeFor(plan.theme, _brightness)),
  );

  void _onQueryChanged() {
    if (!mounted) return;
    setState(() {
      _query = _search.text;
      _resultsOpen = true;
      if (_query.trim().isEmpty) _highlightedCode = null;
    });
  }

  void _onCameraTick() {
    final tween = _cameraTween;
    if (tween == null) return;
    _transform.value = tween.transform(
      Curves.easeOutCubic.transform(_camera.value),
    );
  }

  void _onTransformChanged() {
    if (!mounted) return;
    final zoomedIn = _transform.value.getMaxScaleOnAxis() >= _detailZoom;
    if (zoomedIn == _detailVisible) return;
    setState(() => _detailVisible = zoomedIn);
  }

  /// The building whose chips and floors are showing.
  BuildingGroup get _currentBuilding => _buildings.firstWhere(
    (building) => building.id == _buildingId,
    orElse: () => _buildings.first,
  );

  /// Shows [plan] and remembers it as its building's current floor.
  ///
  /// The search text is deliberately untouched: a visitor comparing "canteen"
  /// hits across two buildings keeps their query and their results.
  void _applyPlan(FloorPlan plan) {
    if (plan.id == _plan.id) return;
    setState(() {
      _plan = plan;
      _buildingId = plan.buildingId;
      _selectedCode = null;
      _highlightedCode = null;
    });
    _lastFloorByBuilding[plan.buildingId] = plan.id;
    _entrance.forward(from: 0);
    _transform.value = Matrix4.identity();
  }

  void _selectFloor(FloorPlan plan) => _applyPlan(plan);

  /// Switches building, resuming that building's last floor.
  void _selectBuilding(BuildingGroup building) {
    if (building.id == _buildingId) return;
    final remembered = _lastFloorByBuilding[building.id];
    final plan = building.floors.firstWhere(
      (candidate) => candidate.id == remembered,
      orElse: () => building.floors.first,
    );
    _applyPlan(plan);
  }

  void _animateMatrix(Matrix4 target) {
    if (_reducedMotion) {
      _transform.value = target;
      return;
    }
    _cameraTween = Matrix4Tween(begin: _transform.value.clone(), end: target);
    _camera.forward(from: 0);
  }

  void _resetView() => _animateMatrix(Matrix4.identity());

  /// Centres [room] at the focus zoom, switching floors first when the room
  /// belongs to another plan.
  Future<void> _goTo(RoomHit hit) async {
    FocusScope.of(context).unfocus();
    final switching = hit.plan.id != _plan.id;
    setState(() {
      _plan = hit.plan;
      _buildingId = hit.plan.buildingId;
      _highlightedCode = hit.room.code;
      _selectedCode = null;
      _resultsOpen = false;
    });
    _lastFloorByBuilding[hit.plan.buildingId] = hit.plan.id;

    if (switching) {
      _entrance.forward(from: 0);
      _transform.value = Matrix4.identity();
    }

    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    _animateTo(hit.room);
  }

  void _animateTo(Room room) {
    final pixelsPerUnit = _pixelsPerUnit;
    final viewport = _viewport;
    if (pixelsPerUnit == null || viewport == null) return;

    final centre = Offset(
      _mapOrigin.dx + (room.rect.center.dx + _padding) * pixelsPerUnit,
      _mapOrigin.dy + (room.rect.center.dy + _padding) * pixelsPerUnit,
    );
    final target = Matrix4.identity()
      ..setEntry(0, 0, _focusScale)
      ..setEntry(1, 1, _focusScale)
      ..setEntry(0, 3, viewport.width / 2 - centre.dx * _focusScale)
      ..setEntry(1, 3, viewport.height / 2 - centre.dy * _focusScale);
    _animateMatrix(target);
  }

  Future<void> _onRoomTap(Room room) async {
    setState(() => _selectedCode = room.code);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _RoomSheet(plan: _plan, room: room),
    );
    if (!mounted) return;
    if (_selectedCode == room.code) setState(() => _selectedCode = null);
  }

  Future<void> _showRoomsSheet() async {
    final room = await showModalBottomSheet<Room>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _RoomsSheet(plan: _plan),
    );
    if (!mounted || room == null) return;
    setState(() => _highlightedCode = room.code);
    _animateTo(room);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Campus Map')),
      body: GlassBackground(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: _buildHeader(context),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: _buildBuildingPicker(context),
              ),
              if (_currentBuilding.hasFloorPicker) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: _buildFloorPicker(context),
                ),
              ],
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: _buildSearch(context),
              ),
              if (_showResults)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: _buildResults(context),
                ),
              const SizedBox(height: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _buildMap(context),
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  /// The big floor badge ("MAIN - 2") and where that floor is.
  Widget _buildHeader(BuildContext context) {
    final theme = _theme;
    return Row(
      children: [
        Container(
          key: const ValueKey('campus_map_badge'),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
          decoration: BoxDecoration(
            color: theme.badgeFill,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Text(
            _plan.badge,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.7,
              color: theme.badgeText,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _plan.placeLabel,
                key: const ValueKey('campus_map_place'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: GlassColors.headingOf(context),
                ),
              ),
              Text(
                '${_plan.listedRooms.length} rooms · ${_plan.floorLabel} floor',
                style: TextStyle(
                  fontSize: 11.5,
                  color: GlassColors.secondaryTextOf(context),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Building chips, wrapped instead of horizontally scrolled so a name is
  /// never cut mid-word at the right edge of a narrow phone.
  Widget _buildBuildingPicker(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final building in _buildings) _buildingChip(context, building),
      ],
    );
  }

  Widget _buildingChip(BuildContext context, BuildingGroup building) {
    final selected = building.id == _buildingId;
    return GlassContainer(
      key: ValueKey('campus_map_building_${building.id}'),
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      borderRadius: 13,
      opacity: selected ? 0.85 : 0.5,
      borderColor: selected ? _activePill(context) : null,
      onTap: () => _selectBuilding(building),
      child: Text(
        building.name,
        maxLines: 1,
        softWrap: false,
        style: TextStyle(
          fontSize: 13,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
          color: GlassColors.headingOf(context),
        ),
      ),
    );
  }

  /// The active pill colour: royal blue in Light Mode, a muted indigo in Dark
  /// Mode, so the selected chip never glares on the charcoal surface.
  Color _activePill(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF7C8BE6)
      : GlassColors.primaryBlue;

  /// Floors of the selected building. Hidden entirely for a one-floor
  /// building - its single chip would only repeat the building chip.
  /// Floor chips, wrapped for the same reason: "Ground" and "1st" stay whole
  /// even when five chips do not fit on one line.
  Widget _buildFloorPicker(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final plan in _currentBuilding.floors) _floorChip(context, plan),
      ],
    );
  }

  Widget _floorChip(BuildContext context, FloorPlan plan) {
    final selected = plan.id == _plan.id;
    return GlassContainer(
      key: ValueKey('campus_map_floor_${plan.id}'),
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
      borderRadius: 13,
      opacity: selected ? 0.85 : 0.5,
      borderColor: selected ? plan.theme.accent : null,
      onTap: () => _selectFloor(plan),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Color.alphaBlend(
                floorThemeFor(plan.theme, _brightness).accent,
                floorThemeFor(plan.theme, _brightness).gradient.first,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            plan.floorLabel,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: GlassColors.headingOf(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearch(BuildContext context) {
    return GlassCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      borderRadius: 14,
      child: TextField(
        key: const ValueKey('campus_map_search'),
        controller: _search,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) {
          final hits = searchRooms(_plans, _query);
          if (hits.isNotEmpty) _goTo(hits.first);
        },
        decoration: InputDecoration(
          border: InputBorder.none,
          // Code, name, category, building or floor: searchRooms decides.
          hintText: 'Search a room, lab, code or building',
          prefixIcon: Icon(
            Icons.search_rounded,
            color: GlassColors.secondaryTextOf(context),
          ),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: _search.clear,
                ),
        ),
      ),
    );
  }

  Widget _buildResults(BuildContext context) {
    final hits = searchRooms(_plans, _query);
    if (hits.isEmpty) {
      return GlassCard(
        key: const ValueKey('campus_map_no_results'),
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Text(
          'No room matches "$_query"',
          style: TextStyle(
            fontSize: 13,
            color: GlassColors.secondaryTextOf(context),
          ),
        ),
      );
    }

    return GlassCard(
      key: const ValueKey('campus_map_results'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final hit in hits.take(4))
            InkWell(
              key: ValueKey('campus_map_result_${hit.room.code}'),
              onTap: () => _goTo(hit),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(3),
                        color: Color.alphaBlend(
                          floorThemeFor(
                            hit.plan.theme,
                            _brightness,
                          ).colorFor(hit.room.category),
                          floorThemeFor(
                            hit.plan.theme,
                            _brightness,
                          ).gradient.last,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${hit.room.code}  ${hit.room.name}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: GlassColors.headingOf(context),
                            ),
                          ),
                          Text(
                            hit.plan.placeLabel,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: GlassColors.secondaryTextOf(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          // A building or category search can match many rooms; say how many,
          // so a capped list never looks like the whole answer.
          if (hits.length > 4)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
              child: Text(
                '${hits.length} rooms match - showing the first 4',
                style: TextStyle(
                  fontSize: 11.5,
                  color: GlassColors.secondaryTextOf(context),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMap(BuildContext context) {
    final theme = _theme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final unitsWidth = _plan.size.width + _padding * 2;
        final unitsHeight = _plan.size.height + _padding * 2;
        // Fit, don't fill. A wide floor (Main 1st/3rd/4th) used to be scaled to
        // the full width and then left a dead gradient band under it, because
        // the map was shorter than the viewport. Fitting both axes gives every
        // floor shape the same breathing margin and no empty void.
        final pixelsPerUnit = math.min(
          constraints.maxWidth / unitsWidth,
          constraints.maxHeight / unitsHeight,
        );
        final mapWidth = unitsWidth * pixelsPerUnit;
        final mapHeight = unitsHeight * pixelsPerUnit;
        final origin = Offset(
          (constraints.maxWidth - mapWidth) / 2,
          (constraints.maxHeight - mapHeight) / 2,
        );

        _pixelsPerUnit = pixelsPerUnit;
        _viewport = Size(constraints.maxWidth, constraints.maxHeight);
        _mapOrigin = origin;

        return ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Stack(
            children: [
              Positioned.fill(child: ColoredBox(color: theme.gradient.last)),
              GestureDetector(
                onDoubleTap: _resetView,
                child: InteractiveViewer(
                  transformationController: _transform,
                  constrained: false,
                  minScale: 0.8,
                  maxScale: 4,
                  boundaryMargin: const EdgeInsets.all(120),
                  child: SizedBox(
                    // The pannable child is exactly the viewport at 1x, with the
                    // fitted plan centred inside it: a wide floor no longer
                    // leaves a dead band below the map, and a double-tap reset
                    // returns to this same framing.
                    width: constraints.maxWidth,
                    height: constraints.maxHeight,
                    child: Stack(
                      children: [
                        Positioned(
                          left: origin.dx,
                          top: origin.dy,
                          width: mapWidth,
                          height: mapHeight,
                          child: RepaintBoundary(
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: AnimatedBuilder(
                                    animation: _entrance,
                                    builder: (context, _) => CustomPaint(
                                      key: ValueKey(
                                        'campus_map_canvas_${_plan.id}',
                                      ),
                                      size: Size(mapWidth, mapHeight),
                                      painter: FloorPainter(
                                        artwork: _artworkFor(_plan),
                                        selectedCode: _selectedCode,
                                        highlightedCode: _highlightedCode,
                                        detailVisible: _detailVisible,
                                        entranceProgress: _entrance.value,
                                      ),
                                    ),
                                  ),
                                ),
                                for (final room in _plan.drawOrder)
                                  Positioned(
                                    left:
                                        (room.rect.left + _padding) *
                                        pixelsPerUnit,
                                    top:
                                        (room.rect.top + _padding) *
                                        pixelsPerUnit,
                                    width: room.rect.width * pixelsPerUnit,
                                    height: room.rect.height * pixelsPerUnit,
                                    child: Semantics(
                                      button: true,
                                      label: _semanticLabel(room),
                                      child: GestureDetector(
                                        key: ValueKey(
                                          'campus_map_room_${room.code}',
                                        ),
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => _onRoomTap(room),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(left: 10, bottom: 10, child: _legendButton(context)),
              Positioned(right: 10, bottom: 10, child: _roomsButton(context)),
            ],
          ),
        );
      },
    );
  }

  static String _semanticLabel(Room room) =>
      room.name == room.code ? room.name : '${room.code}, ${room.name}';

  Widget _legendButton(BuildContext context) {
    return GlassContainer(
      key: const ValueKey('campus_map_legend_toggle'),
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      borderRadius: 12,
      opacity: 0.88,
      onTap: _showLegendSheet,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.legend_toggle_rounded,
            size: 16,
            color: GlassColors.primaryBlue,
          ),
          const SizedBox(width: 6),
          Text(
            'Legend',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: GlassColors.headingOf(context),
            ),
          ),
        ],
      ),
    );
  }

  /// The Legend: a sheet naming every icon the canvas can draw and explaining
  /// what it means. The map itself carries no sign captions at all.
  Future<void> _showLegendSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _LegendSheet(plan: _plan),
    );
  }

  Widget _roomsButton(BuildContext context) {
    return GlassContainer(
      key: const ValueKey('campus_map_rooms_button'),
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      borderRadius: 12,
      opacity: 0.88,
      onTap: _showRoomsSheet,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.format_list_bulleted_rounded,
            size: 16,
            color: GlassColors.primaryBlue,
          ),
          const SizedBox(width: 6),
          Text(
            'Rooms',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: GlassColors.headingOf(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _SheetSurface extends StatelessWidget {
  const _SheetSurface({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: GlassColors.surfaceOf(context),
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(top: false, child: child),
    );
  }
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 42,
        height: 4,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(2),
          color: GlassColors.borderOf(context),
        ),
      ),
    );
  }
}

class _RoomSheet extends StatelessWidget {
  const _RoomSheet({required this.plan, required this.room});

  final FloorPlan plan;
  final Room room;

  @override
  Widget build(BuildContext context) {
    // The sheet follows the app's brightness like the map behind it.
    final theme = floorThemeFor(plan.theme, Theme.of(context).brightness);
    return _SheetSurface(
      key: const ValueKey('campus_map_room_sheet'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 10, 22, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SheetHandle(),
            const SizedBox(height: 18),
            Text(
              room.code,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
                color: GlassColors.headingOf(context),
              ),
            ),
            if (room.name != room.code) ...[
              const SizedBox(height: 4),
              Text(
                room.name,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: GlassColors.headingOf(context),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _SheetPill(
                  label: room.category.label,
                  color: theme.colorFor(room.category),
                ),
                _SheetPill(label: plan.placeLabel, color: theme.accent),
              ],
            ),
            if (room.note != null) ...[
              const SizedBox(height: 14),
              Text(
                room.note!,
                style: TextStyle(
                  fontSize: 12.5,
                  color: GlassColors.secondaryTextOf(context),
                ),
              ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: GlassOutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                height: 44,
                borderRadius: 12,
                child: const Text('Close'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetPill extends StatelessWidget {
  const _SheetPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        color: color.withValues(alpha: 0.18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              color: color,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: GlassColors.headingOf(context),
            ),
          ),
        ],
      ),
    );
  }
}

/// The Legend: every icon the floor plan can draw, with its name and a line on
/// what it means, plus the room colours of the floor on screen.
class _LegendSheet extends StatelessWidget {
  const _LegendSheet({required this.plan});

  final FloorPlan plan;

  /// In the order a visitor meets them, so the guide reads like a walk through
  /// the building rather than an alphabet of symbols.
  static const List<AmenityKind> _amenities = [
    AmenityKind.stairs,
    AmenityKind.stairsUpDown,
    AmenityKind.ramp,
    AmenityKind.landing,
    AmenityKind.lift,
    AmenityKind.drinkingWater,
    AmenityKind.fireExtinguisher,
  ];

  static const List<SignKind> _signs = [
    SignKind.exit,
    SignKind.noticeBoard,
    SignKind.direction,
  ];

  @override
  Widget build(BuildContext context) {
    final theme = floorThemeFor(plan.theme, Theme.of(context).brightness);
    // Every destination this floor's signs and corridors point to, in data
    // order and without repeats.
    final waypoints = <String>{
      for (final label in plan.labels) label.text,
      for (final arrow in plan.arrows) arrow.label,
      for (final corridor in plan.corridors)
        if (corridor.endLabel != null) corridor.endLabel!,
    }.toList();

    return _SheetSurface(
      key: const ValueKey('campus_map_legend'),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.78,
        child: Column(
          children: [
            const SizedBox(height: 10),
            const _SheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 14, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Legend',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: GlassColors.headingOf(context),
                          ),
                        ),
                        Text(
                          'Every sign and room colour on the map',
                          style: TextStyle(
                            fontSize: 12,
                            color: GlassColors.secondaryTextOf(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('campus_map_legend_close'),
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _LegendSection('Signs & symbols'),
                    for (final kind in _amenities)
                      _LegendRow(
                        path: amenitySymbol(kind),
                        name: kind.label,
                        description: kind.description,
                        color: theme.amenityColor,
                        backdrop: theme.amenityBackdrop,
                      ),
                    for (final kind in _signs)
                      _LegendRow(
                        path: signSymbol(kind),
                        name: kind.label,
                        description: kind.description,
                        color: theme.amenityColor,
                        backdrop: theme.amenityBackdrop,
                        filled: kind == SignKind.direction,
                      ),
                    if (waypoints.isNotEmpty) ...[
                      const _LegendSection('Where this floor points'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final point in waypoints)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(9),
                                color: theme.accent.withValues(alpha: 0.12),
                              ),
                              child: Text(
                                point,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: GlassColors.headingOf(context),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                    const _LegendSection('Room colours'),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        for (final category in plan.categoriesPresent)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(3),
                                  border: Border.all(
                                    color: GlassColors.borderOf(context),
                                  ),
                                  color: Color.alphaBlend(
                                    theme.colorFor(category),
                                    theme.gradient.last,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                category.label,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: GlassColors.secondaryTextOf(context),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendSection extends StatelessWidget {
  const _LegendSection(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.1,
          color: GlassColors.secondaryTextOf(context),
        ),
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.path,
    required this.name,
    required this.description,
    required this.color,
    required this.backdrop,
    this.filled = false,
  });

  final Path path;
  final String name;
  final String description;
  final Color color;
  final Color backdrop;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SignGlyph(
            path: path,
            color: color,
            backdrop: backdrop,
            filled: filled,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: GlassColors.headingOf(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.25,
                    color: GlassColors.secondaryTextOf(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One legend symbol: the same vector the canvas paints, in a round chip.
class _SignGlyph extends StatelessWidget {
  const _SignGlyph({
    required this.path,
    required this.color,
    required this.backdrop,
    this.filled = false,
  });

  final Path path;
  final Color color;
  final Color backdrop;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: backdrop,
        border: Border.all(color: GlassColors.borderOf(context)),
      ),
      child: CustomPaint(
        painter: _GlyphPainter(path: path, color: color, filled: filled),
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter({
    required this.path,
    required this.color,
    required this.filled,
  });

  final Path path;
  final Color color;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height) * 0.58;
    canvas.save();
    canvas.translate((size.width - side) / 2, (size.height - side) / 2);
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

  @override
  bool shouldRepaint(covariant _GlyphPainter oldDelegate) =>
      oldDelegate.path != path ||
      oldDelegate.color != color ||
      oldDelegate.filled != filled;
}

class _RoomsSheet extends StatelessWidget {
  const _RoomsSheet({required this.plan});

  final FloorPlan plan;

  @override
  Widget build(BuildContext context) {
    final rooms = plan.listedRooms.toList();
    final theme = floorThemeFor(plan.theme, Theme.of(context).brightness);

    return _SheetSurface(
      key: const ValueKey('campus_map_rooms_sheet'),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.68,
        child: Column(
          children: [
            const SizedBox(height: 10),
            const _SheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 14, 12, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Rooms',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: GlassColors.headingOf(context),
                          ),
                        ),
                        Text(
                          '${plan.placeLabel} - ${rooms.length} rooms',
                          style: TextStyle(
                            fontSize: 12,
                            color: GlassColors.secondaryTextOf(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
                itemCount: rooms.length,
                itemBuilder: (context, index) {
                  final room = rooms[index];
                  return ListTile(
                    key: ValueKey('campus_map_room_row_${room.code}'),
                    onTap: () => Navigator.of(context).pop(room),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    leading: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(3),
                        color: Color.alphaBlend(
                          theme.colorFor(room.category),
                          theme.gradient.last,
                        ),
                      ),
                    ),
                    title: Text(
                      room.code,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: GlassColors.headingOf(context),
                      ),
                    ),
                    subtitle: Text(
                      room.name,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: GlassColors.secondaryTextOf(context),
                      ),
                    ),
                    trailing: Text(
                      room.category.label,
                      style: TextStyle(
                        fontSize: 11,
                        color: GlassColors.secondaryTextOf(context),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
