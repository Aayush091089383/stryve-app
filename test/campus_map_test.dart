import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:stryve/campus_map/campus_map_page.dart';
import 'package:stryve/campus_map/floor_data.dart';
import 'package:stryve/campus_map/floor_models.dart';
import 'package:stryve/campus_map/floor_painter.dart';

bool _containsRect(Rect outer, Rect inner) =>
    inner.left >= outer.left &&
    inner.top >= outer.top &&
    inner.right <= outer.right &&
    inner.bottom <= outer.bottom;

/// A shared-wall seam: the supplied schematic has a few 1-unit strips where a
/// room edge overlaps its neighbour. Anything thicker is a real overlap.
bool _isSeam(Rect overlap) => overlap.width <= 1.0 || overlap.height <= 1.0;

/// Green: the green channel clearly leads the other two.
bool _isGreen(Color color) => color.g > color.r && color.g > color.b;

/// Pink: red and blue both lead green.
bool _isPink(Color color) => color.r > color.g && color.b > color.g;

/// Tan: a warm brown, red over green over blue.
bool _isTan(Color color) => color.r > color.g && color.g > color.b;

void main() {
  group('Floor data integrity', () {
    test('every room and amenity lies inside its floor canvas', () {
      for (final plan in floorPlans) {
        for (final room in plan.rooms) {
          expect(
            plan.bounds.intersect(room.rect),
            room.rect,
            reason: '${plan.title}: ${room.code} is outside the canvas',
          );
        }
        for (final amenity in plan.amenities) {
          expect(
            plan.bounds.intersect(amenity.rect),
            amenity.rect,
            reason: '${plan.title}: ${amenity.kind.name} is outside the canvas',
          );
        }
        for (final label in plan.labels) {
          expect(
            plan.bounds.contains(label.position),
            isTrue,
            reason: '${plan.title}: "${label.text}" is outside the canvas',
          );
        }
      }
    });

    test('room codes are unique on every floor', () {
      for (final plan in floorPlans) {
        final codes = plan.rooms.map((room) => room.code).toList();
        expect(
          codes.toSet().length,
          codes.length,
          reason: '${plan.title} repeats a room code',
        );
      }
    });

    test('rooms do not overlap except sub-blocks and shared wall seams', () {
      for (final plan in floorPlans) {
        final rooms = plan.rooms;
        for (var i = 0; i < rooms.length; i++) {
          for (var j = i + 1; j < rooms.length; j++) {
            final a = rooms[i];
            final b = rooms[j];
            final overlap = a.rect.intersect(b.rect);
            if (overlap.width <= 0 || overlap.height <= 0) continue;
            if (a.isSubRoom || b.isSubRoom) continue;
            if (_containsRect(a.rect, b.rect) ||
                _containsRect(b.rect, a.rect)) {
              continue;
            }
            if (_isSeam(overlap)) continue;
            fail(
              '${plan.title}: ${a.code} overlaps ${b.code} '
              '(${overlap.width} x ${overlap.height})',
            );
          }
        }
      }
    });

    test('the workshop floor carries all thirteen of its rooms', () {
      final plan = workshopGroundFloor;
      expect(plan.rooms.where((room) => !room.isSubRoom).length, 13);
      expect(plan.size, const Size(100, 320));
      expect(plan.rooms.map((room) => room.code), contains('WL10'));
      expect(
        plan.rooms.firstWhere((room) => room.code == 'WL10').note,
        'Shown on wall map',
      );
      final workshop = plan.rooms.firstWhere((room) => room.code == 'W001');
      expect(workshop.zones.map((zone) => zone.label), [
        'Fitting',
        'Welding',
        'Carpentry',
      ]);
    });

    test('the main building floor carries the named rooms', () {
      final plan = mainBuildingGroundFloor;
      expect(plan.size, const Size(100, 136));

      const expected = {
        'M111A': 'College Canteen',
        'M111C': 'College Canteen',
        'M111D': "Gent's Toilet",
        'M111E': 'Maintenance Room',
        'M110A': 'Seminar Hall',
        'M110D': 'Equal Opportunity Cell',
        'M110': 'Examination Control Office',
        'M109': 'CAD CAM Laboratory',
        'M108': 'Metallurgy Laboratory',
        'M107': 'Seminar Hall',
        'Central Store': 'Central Store',
        'Pantry': 'Pantry',
        'M106': 'College Office',
        'M102': "Principal's Cabin / Board Room",
        'M103': "Gent's Staff Toilet",
        'M104': "Ladie's Staff Toilet",
        'M102A': 'Meeting Hall',
        'M113': 'Secretary and Treasurer (GES) Cabin',
        'M112B': "Establishment Director's Cabin",
        'M112A': "Project Director's Cabin",
        'Reception': 'Reception',
        'Entrance Porch': 'Entrance Porch',
      };

      for (final entry in expected.entries) {
        final room = plan.rooms.firstWhere(
          (candidate) => candidate.code == entry.key,
          orElse: () => fail('Missing room ${entry.key}'),
        );
        expect(room.name, entry.value);
      }

      expect(plan.blocks.single.label, 'STAGE');
      expect(plan.youAreHere?.label, 'Notice board');
      expect(plan.corridors.last.endLabel, 'Towards Laboratory Building');
    });

    test('floors carry their building, floor label and badge', () {
      expect(floorPlans.length, 9);

      expect(workshopGroundFloor.id, 'workshop_g');
      expect(workshopGroundFloor.buildingId, 'workshop');
      expect(workshopGroundFloor.buildingName, 'Workshop');
      expect(workshopGroundFloor.floorLabel, 'Ground');
      expect(workshopGroundFloor.badge, 'WORKSHOP - G');
      expect(workshopGroundFloor.placeLabel, 'Workshop - Ground Floor');
      expect(workshopGroundFloor.title, 'Workshop - Ground Floor');
      expect(workshopGroundFloor.theme.id, 'blueprint');
      expect(
        workshopGroundFloor.theme.entranceStyle,
        EntranceStyle.fadeFromEntrance,
      );

      expect(mainBuildingGroundFloor.id, 'main_g');
      expect(mainBuildingGroundFloor.buildingId, 'main');
      expect(mainBuildingGroundFloor.buildingName, 'Main Building');
      expect(mainBuildingGroundFloor.floorLabel, 'Ground');
      expect(mainBuildingGroundFloor.badge, 'MAIN - G');
      expect(
        mainBuildingGroundFloor.placeLabel,
        'Main Building - Ground Floor',
      );
      expect(mainBuildingGroundFloor.theme.id, 'campus_glass');
      expect(
        mainBuildingGroundFloor.theme.entranceStyle,
        EntranceStyle.scaleFromCentre,
      );
    });

    test('floors group into their buildings in data order', () {
      final groups = groupByBuilding(floorPlans);
      expect(groups.map((group) => group.id), ['workshop', 'main', 'lab']);
      expect(groups.map((group) => group.name), [
        'Workshop',
        'Main Building',
        'Laboratory Building',
      ]);
      expect(groups.first.floors.single.id, 'workshop_g');
      // The workshop has a single floor, so it shows no floor row; the other
      // two buildings have several.
      expect(groups.first.hasFloorPicker, isFalse);
      expect(groups[1].floors.length, 5);
      expect(groups[1].hasFloorPicker, isTrue);
      expect(groups[2].floors.length, 3);
      expect(groups[2].hasFloorPicker, isTrue);
    });

    test('the laboratory building offers three floors and its own themes', () {
      final lab = groupByBuilding(floorPlans)
          .firstWhere((group) => group.id == 'lab');
      expect(lab.floors.map((floor) => floor.id), ['lab_1', 'lab_2', 'lab_3']);
      expect(lab.floors.map((floor) => floor.floorLabel), [
        '1st',
        '2nd',
        '3rd',
      ]);
      expect(lab.floors.map((floor) => floor.badge), [
        'LAB - 1',
        'LAB - 2',
        'LAB - 3',
      ]);
      expect(lab.floors.map((floor) => floor.theme.id), [
        'lab_circuit',
        'lab_hex',
        'lab_scanline',
      ]);
      expect(lab.floors.map((floor) => floor.size), [
        const Size(60, 240),
        const Size(60, 280),
        const Size(50, 230),
      ]);
      expect(lab.floors.first.placeLabel, 'Laboratory Building - 1st Floor');
    });

    test('the laboratory floors carry the rooms printed on their lists', () {
      expect(laboratoryFirstFloor.rooms.length, 9);
      expect(laboratorySecondFloor.rooms.length, 11);
      expect(laboratoryThirdFloor.rooms.length, 6);

      final server = laboratoryFirstFloor.rooms.firstWhere(
        (room) => room.code == 'Server Room',
      );
      expect(server.isSubRoom, isTrue);
      expect(server.fillColor, isNotNull);
      expect(
        laboratoryFirstFloor.rooms
            .firstWhere((room) => room.code == 'L204B')
            .note,
        'Listed as Faculty Room',
      );
      expect(
        laboratoryFirstFloor.rooms
            .firstWhere((room) => room.code == 'L201B')
            .note,
        'Listed as Faculty Room',
      );
      expect(
        laboratorySecondFloor.rooms
            .firstWhere((room) => room.code == 'L302A')
            .note,
        contains('L302B'),
      );
      expect(
        laboratorySecondFloor.rooms
            .firstWhere((room) => room.code == 'Instructional Area')
            .category,
        RoomCategory.instructional,
      );
      expect(
        laboratoryThirdFloor.rooms
            .firstWhere((room) => room.code == 'L402D')
            .fillColor,
        isNotNull,
      );
      expect(
        laboratoryThirdFloor.rooms
            .firstWhere((room) => room.code == 'L401A')
            .name,
        'Sir M.S. Gosavi Seminar Hall',
      );
    });

    test('the colour blocks are shapes, not rooms', () {
      expect(
        laboratoryFirstFloor.blocks.single.category,
        RoomCategory.computerCentre,
      );
      expect(laboratorySecondFloor.blocks.single.category, RoomCategory.lab);
      for (final plan in [laboratoryFirstFloor, laboratorySecondFloor]) {
        final block = plan.blocks.single;
        expect(block.label.isEmpty, isTrue);
        expect(
          plan.listedRooms.any((room) => room.rect == block.rect),
          isFalse,
          reason: '${plan.id}: a block must not be a searchable room',
        );
      }
    });

    test('the main building offers five floors, each with its own theme', () {
      final main = groupByBuilding(floorPlans)
          .firstWhere((group) => group.id == 'main');
      expect(main.floors.map((floor) => floor.id), [
        'main_g',
        'main_1',
        'main_2',
        'main_3',
        'main_4',
      ]);
      expect(main.floors.map((floor) => floor.floorLabel), [
        'Ground',
        '1st',
        '2nd',
        '3rd',
        '4th',
      ]);
      expect(main.floors.map((floor) => floor.badge), [
        'MAIN - G',
        'MAIN - 1',
        'MAIN - 2',
        'MAIN - 3',
        'MAIN - 4',
      ]);
      expect(main.floors.map((floor) => floor.theme.id), [
        'campus_glass',
        'main_sunrise',
        'main_mint',
        'main_violet',
        'main_sky',
      ]);
      for (final floor in main.floors.skip(1)) {
        expect(floor.size, const Size(200, 100));
        expect(floor.buildingName, 'Main Building');
        expect(floor.placeLabel, 'Main Building - ${floor.floorLabel} Floor');
      }
    });

    test('the upper floors carry the rooms printed on their lists', () {
      expect(mainBuildingFirstFloor.rooms.length, 21);
      expect(mainBuildingSecondFloor.rooms.length, 18);
      expect(
        mainBuildingThirdFloor.rooms.where((room) => !room.isSubRoom).length,
        19,
      );
      expect(mainBuildingFourthFloor.rooms.length, 19);

      // Floor 1 has its own layout, not the template.
      expect(mainBuildingFirstFloor.rooms.first.code, 'M211A');
      expect(mainBuildingFirstFloor.rooms.first.category, RoomCategory.hall);
      expect(
        mainBuildingFirstFloor.rooms
            .firstWhere((room) => room.code == 'Faculty Room')
            .category,
        RoomCategory.faculty,
      );
      expect(
        mainBuildingFirstFloor.rooms
            .firstWhere((room) => room.code == 'M213')
            .category,
        RoomCategory.office,
      );

      // Floors 2 to 4 share the template and differ only in their names.
      expect(
        mainBuildingSecondFloor.rooms
            .firstWhere((room) => room.code == 'M314')
            .category,
        RoomCategory.commonRoom,
      );
      expect(
        mainBuildingSecondFloor.rooms
            .firstWhere((room) => room.code == 'Store Room')
            .name,
        'Store Room',
      );
      final hode = mainBuildingThirdFloor.rooms.firstWhere(
        (room) => room.code == 'HOD E&TC',
      );
      expect(hode.isSubRoom, isTrue);
      expect(
        mainBuildingThirdFloor.rooms
            .firstWhere((room) => room.code == 'M418A')
            .note,
        'Drawn blue on the wall map',
      );
      expect(
        mainBuildingThirdFloor.rooms
            .firstWhere((room) => room.code == 'M419')
            .name,
        'Central Store',
      );
      expect(
        mainBuildingFourthFloor.rooms
            .firstWhere((room) => room.code == 'M510')
            .category,
        RoomCategory.tutorial,
      );
      expect(
        mainBuildingFourthFloor.rooms
            .firstWhere((room) => room.code == 'M518A')
            .note,
        'Drawn blue on the wall map',
      );
      expect(
        mainBuildingFourthFloor.rooms
            .firstWhere((room) => room.code == 'M519')
            .name,
        'Stationary Store',
      );
    });
  });

  group('Floor themes', () {
    test('nine themes are defined up front, with unique ids', () {
      expect(floorThemes.length, 9);
      expect(
        floorThemes.map((theme) => theme.id).toSet().length,
        floorThemes.length,
      );
    });

    test('every theme states one of the five background styles', () {
      expect(
        workshopGroundFloor.theme.backgroundStyle,
        BackgroundStyle.blueprintGrid,
      );
      expect(
        mainBuildingGroundFloor.theme.backgroundStyle,
        BackgroundStyle.glassGradient,
      );
      expect(
        [for (final theme in floorThemes) theme.backgroundStyle],
        containsAll([
          BackgroundStyle.blueprintGrid,
          BackgroundStyle.glassGradient,
          BackgroundStyle.circuitDots,
          BackgroundStyle.hexGrid,
          BackgroundStyle.scanlines,
        ]),
      );
    });

    test('every theme colours every category, so the legend stays valid', () {
      for (final theme in floorThemes) {
        for (final category in RoomCategory.values) {
          expect(
            theme.categoryColors.containsKey(category),
            isTrue,
            reason: '${theme.id} has no colour for ${category.name}',
          );
        }
      }
    });

    test('the new categories keep their hue on every theme', () {
      for (final theme in floorThemes) {
        expect(
          theme.colorFor(RoomCategory.tutorial),
          theme.colorFor(RoomCategory.lab),
          reason: '${theme.id}: a tutorial reads as a laboratory',
        );
        expect(
          _isGreen(theme.colorFor(RoomCategory.classroom)),
          isTrue,
          reason: '${theme.id}: classroom is not green',
        );
        expect(
          _isPink(theme.colorFor(RoomCategory.commonRoom)),
          isTrue,
          reason: '${theme.id}: common room is not pink',
        );
        expect(
          _isPink(theme.colorFor(RoomCategory.faculty)),
          isTrue,
          reason: '${theme.id}: faculty is not pink',
        );
        expect(
          _isTan(theme.colorFor(RoomCategory.computerCentre)),
          isTrue,
          reason: '${theme.id}: computer centre is not tan',
        );
      }
    });

    test('a theme exposes its palette in one place', () {
      final palette = workshopGroundFloor.theme.palette;
      expect(palette.background, workshopGroundFloor.theme.gradient);
      expect(palette.accent, workshopGroundFloor.theme.accent);
      expect(palette.secondary, workshopGroundFloor.theme.secondaryAccent);
      expect(palette.label, workshopGroundFloor.theme.roomLabel);
    });
  });

  group('Campus map search', () {
    test('finds a room by its code, case-insensitively', () {
      final hits = searchRooms(floorPlans, 'wl03');
      expect(hits.length, 1);
      expect(hits.single.room.code, 'WL03');
      expect(hits.single.plan.id, 'workshop_g');
    });

    test('searches every building, not just the open floor', () {
      final hits = searchRooms(floorPlans, 'canteen');
      expect(hits.map((hit) => hit.room.code), containsAll(['M111A', 'M111C']));
      expect(hits.length, 2);
      expect(hits.every((hit) => hit.plan.id == 'main_g'), isTrue);
    });

    test('a hit carries the place it belongs to', () {
      final hit = searchRooms(floorPlans, 'canteen').first;
      expect(hit.plan.placeLabel, 'Main Building - Ground Floor');
    });

    test('finds an upper-floor room by its code', () {
      final hits = searchRooms(floorPlans, 'm307');
      expect(hits.length, 1);
      expect(hits.single.room.code, 'M307');
      expect(hits.single.plan.id, 'main_2');
      expect(hits.single.plan.floorLabel, '2nd');
    });

    test('finds a laboratory by name on the third floor', () {
      final hits = searchRooms(floorPlans, 'vlsi');
      expect(hits.single.room.code, 'M401');
      expect(hits.single.plan.id, 'main_3');
    });

    test('finds the stationary store on the fourth floor', () {
      final hits = searchRooms(floorPlans, 'stationary');
      expect(hits.single.room.code, 'M519');
      expect(hits.single.plan.id, 'main_4');
    });

    test('an upper-floor hit names its floor', () {
      final hit = searchRooms(floorPlans, 'stationary').single;
      expect(hit.plan.placeLabel, 'Main Building - 4th Floor');
    });

    test('finds the HPC project lab on the laboratory 2nd floor', () {
      final hits = searchRooms(floorPlans, 'l303b');
      expect(hits.length, 1);
      expect(hits.single.room.code, 'L303B');
      expect(hits.single.plan.id, 'lab_2');
      expect(hits.single.plan.placeLabel, 'Laboratory Building - 2nd Floor');
    });

    test('finds the seminar hall by its printed name', () {
      final hits = searchRooms(floorPlans, 'gosavi');
      expect(hits.single.room.code, 'L401A');
      expect(hits.single.plan.id, 'lab_3');
    });

    test('finds the physics lab on the laboratory 2nd floor', () {
      final hits = searchRooms(floorPlans, 'physics');
      expect(hits.single.room.code, 'L302C');
      expect(hits.single.plan.id, 'lab_2');
    });

    test('a laboratory hit names its floor', () {
      final hit = searchRooms(floorPlans, 'physics').single;
      expect(hit.plan.placeLabel, 'Laboratory Building - 2nd Floor');
    });

    test('unknown text finds nothing', () {
      expect(searchRooms(floorPlans, 'zzzz'), isEmpty);
      expect(searchRooms(floorPlans, '   '), isEmpty);
    });

    test('finds rooms by their category label, on any floor', () {
      final hits = searchRooms(floorPlans, 'classroom');
      expect(hits, isNotEmpty);
      expect(
        hits.every((hit) => hit.room.category == RoomCategory.classroom),
        isTrue,
      );
      // Not just the floor that happens to be open.
      expect(hits.map((hit) => hit.plan.id).toSet().length, greaterThan(1));
      // Category matching is case-insensitive too.
      expect(searchRooms(floorPlans, 'CLASSROOM').length, hits.length);
    });

    test('the word "laboratory" reaches labs without knowing their codes', () {
      final hits = searchRooms(floorPlans, 'laboratory');
      expect(hits, isNotEmpty);
      expect(
        hits.where((hit) => hit.room.category == RoomCategory.lab),
        isNotEmpty,
      );
    });

    test('finds every room of a building by its name', () {
      final hits = searchRooms(floorPlans, 'laboratory building');
      expect(hits, isNotEmpty);
      expect(hits.every((hit) => hit.plan.buildingId == 'lab'), isTrue);
      expect(hits.map((hit) => hit.plan.id).toSet(), contains('lab_2'));
    });

    test('finds a floor by its label, in every building that has one', () {
      final hits = searchRooms(floorPlans, '2nd floor');
      expect(hits, isNotEmpty);
      expect(hits.every((hit) => hit.plan.floorLabel == '2nd'), isTrue);
      expect(
        hits.map((hit) => hit.plan.buildingId).toSet(),
        containsAll(<String>['main', 'lab']),
      );
    });
  });

  group('FloorPainter', () {
    test('repaints only when selection, highlight or detail changes', () {
      final artwork = FloorArtwork(workshopGroundFloor);
      addTearDown(artwork.dispose);
      final base = FloorPainter(artwork: artwork, entranceProgress: 1);

      expect(
        base.shouldRepaint(FloorPainter(artwork: artwork, entranceProgress: 1)),
        isFalse,
      );
      expect(
        base.shouldRepaint(
          FloorPainter(
            artwork: artwork,
            selectedCode: 'WL03',
            entranceProgress: 1,
          ),
        ),
        isTrue,
      );
      expect(
        base.shouldRepaint(
          FloorPainter(
            artwork: artwork,
            highlightedCode: 'WL03',
            entranceProgress: 1,
          ),
        ),
        isTrue,
      );
      expect(
        base.shouldRepaint(
          FloorPainter(
            artwork: artwork,
            detailVisible: true,
            entranceProgress: 1,
          ),
        ),
        isTrue,
      );
    });

    test('the background is recorded once and replayed by every paint', () {
      final artwork = FloorArtwork(workshopGroundFloor);
      addTearDown(artwork.dispose);

      final recorded = artwork.backgroundPicture;
      final recorder = ui.PictureRecorder();
      FloorPainter(
        artwork: artwork,
        entranceProgress: 1,
      ).paint(ui.Canvas(recorder), const Size(400, 900));
      recorder.endRecording().dispose();

      expect(identical(artwork.backgroundPicture, recorded), isTrue);
    });

    test('every background style records a picture', () {
      final plans = <FloorPlan>[
        workshopGroundFloor,
        mainBuildingGroundFloor,
        laboratoryFirstFloor,
        laboratorySecondFloor,
        laboratoryThirdFloor,
      ];

      for (final plan in plans) {
        final artwork = FloorArtwork(plan);
        addTearDown(artwork.dispose);
        expect(artwork.backgroundPicture, isNotNull, reason: plan.id);
      }
    });
  });

  group('CampusMapPage', () {
    Future<void> pumpMap(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MaterialApp(home: CampusMapPage()));
      await tester.pumpAndSettle();
    }

    FloorPainter painterOf(WidgetTester tester, String floorId) {
      final paint = tester.widget<CustomPaint>(
        find.byKey(ValueKey('campus_map_canvas_$floorId')),
      );
      return paint.painter! as FloorPainter;
    }

    testWidgets('opens on the workshop floor with its badge and theme', (
      tester,
    ) async {
      await pumpMap(tester);

      // One chip per building, and no floor row: each has a single floor.
      expect(find.text('Workshop'), findsOneWidget);
      expect(find.text('Main Building'), findsOneWidget);
      expect(find.text('WORKSHOP - G'), findsOneWidget);
      expect(find.text('Workshop - Ground Floor'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('campus_map_floor_workshop_g')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('campus_map_floor_main_g')),
        findsNothing,
      );
      expect(painterOf(tester, 'workshop_g').theme.id, 'blueprint');
    });

    testWidgets('switching building changes the theme, canvas and badge', (
      tester,
    ) async {
      await pumpMap(tester);

      await tester.tap(find.byKey(const ValueKey('campus_map_building_main')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('campus_map_canvas_main_g')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('campus_map_canvas_workshop_g')),
        findsNothing,
      );
      expect(painterOf(tester, 'main_g').theme.id, 'campus_glass');
      expect(find.text('MAIN - G'), findsOneWidget);
      expect(find.text('Main Building - Ground Floor'), findsOneWidget);
    });

    testWidgets('tapping a room opens its detail sheet', (tester) async {
      await pumpMap(tester);

      // The map's double-tap-to-reset recogniser holds a single tap until its
      // own window closes, so the sheet arrives a moment later.
      await tester.tap(find.byKey(const ValueKey('campus_map_room_WL07')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      final sheet = find.byKey(const ValueKey('campus_map_room_sheet'));
      expect(sheet, findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.text('WL07')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Material Testing Lab')),
        findsOneWidget,
      );
    });

    testWidgets('the Rooms sheet lists the current floor only', (tester) async {
      await pumpMap(tester);

      await tester.tap(find.byKey(const ValueKey('campus_map_building_main')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('campus_map_rooms_button')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('campus_map_rooms_sheet')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('campus_map_room_row_M111A')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('campus_map_room_row_M106')),
        findsOneWidget,
      );
      // The workshop's rooms belong to the other building's floor.
      expect(
        find.byKey(const ValueKey('campus_map_room_row_WL07')),
        findsNothing,
      );
    });

    testWidgets('the Legend button opens the full sign guide', (tester) async {
      await pumpMap(tester);

      final legend = find.byKey(const ValueKey('campus_map_legend'));
      expect(legend, findsNothing);

      await tester.tap(find.byKey(const ValueKey('campus_map_legend_toggle')));
      await tester.pumpAndSettle();
      expect(legend, findsOneWidget);

      // The map carries no sign captions, so every icon the canvas can draw is
      // named and explained here.
      for (final name in [
        'Stairs',
        'Stairs up/down',
        'Ramp',
        'Landing',
        'Lift',
        'Drinking water',
        'Fire extinguisher',
        'Exit / Passage',
        'Notice board',
        'Directional arrow',
      ]) {
        expect(
          find.descendant(of: legend, matching: find.text(name)),
          findsOneWidget,
          reason: 'the legend should explain "$name"',
        );
      }
      expect(
        find.descendant(of: legend, matching: find.text('Laboratory')),
        findsWidgets,
      );

      await tester.tap(find.byKey(const ValueKey('campus_map_legend_close')));
      await tester.pumpAndSettle();
      expect(legend, findsNothing);
    });

    testWidgets('a search hit names the place it is on', (tester) async {
      await pumpMap(tester);

      await tester.enterText(
        find.byKey(const ValueKey('campus_map_search')),
        'canteen',
      );
      await tester.pumpAndSettle();

      // Both canteens are on the main building's ground floor.
      expect(find.text('Main Building - Ground Floor'), findsNWidgets(2));
    });

    testWidgets('choosing a hit switches building and floor, then highlights', (
      tester,
    ) async {
      await pumpMap(tester);

      await tester.enterText(
        find.byKey(const ValueKey('campus_map_search')),
        'canteen',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('campus_map_result_M111C')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('campus_map_canvas_main_g')),
        findsOneWidget,
      );
      expect(painterOf(tester, 'main_g').highlightedCode, 'M111C');
      expect(find.text('MAIN - G'), findsOneWidget);
      expect(find.byKey(const ValueKey('campus_map_results')), findsNothing);
    });

    testWidgets('searching a category lists hits from every building', (
      tester,
    ) async {
      await pumpMap(tester);

      await tester.enterText(
        find.byKey(const ValueKey('campus_map_search')),
        'classroom',
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('campus_map_no_results')), findsNothing);
      expect(find.byKey(const ValueKey('campus_map_results')), findsOneWidget);

      // The first hit is named together with the building and floor it is on.
      final first = searchRooms(floorPlans, 'classroom').first;
      expect(first.plan.id, isNot('workshop_g'));
      expect(find.text(first.plan.placeLabel), findsWidgets);
    });

    testWidgets('submitting a room code opens its floor and highlights it', (
      tester,
    ) async {
      await pumpMap(tester);

      await tester.enterText(
        find.byKey(const ValueKey('campus_map_search')),
        'm307',
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('campus_map_canvas_main_2')),
        findsOneWidget,
      );
      expect(painterOf(tester, 'main_2').highlightedCode, 'M307');
      expect(find.text('MAIN - 2'), findsOneWidget);
    });

    testWidgets('switching building keeps the current search text', (
      tester,
    ) async {
      await pumpMap(tester);

      await tester.enterText(
        find.byKey(const ValueKey('campus_map_search')),
        'canteen',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('campus_map_building_main')));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('campus_map_search')),
      );
      expect(field.controller?.text, 'canteen');
      expect(
        find.byKey(const ValueKey('campus_map_result_M111A')),
        findsOneWidget,
      );
    });

    testWidgets('the main building shows five floor chips and remembers the '
        'last floor', (tester) async {
      await pumpMap(tester);

      // The workshop has one floor, so it still shows no floor row.
      expect(
        find.byKey(const ValueKey('campus_map_floor_workshop_g')),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('campus_map_building_main')));
      await tester.pumpAndSettle();
      for (final id in ['main_g', 'main_1', 'main_2', 'main_3', 'main_4']) {
        expect(
          find.byKey(ValueKey('campus_map_floor_$id')),
          findsOneWidget,
          reason: 'Missing floor chip for $id',
        );
      }
      expect(find.text('1st'), findsOneWidget);
      expect(find.text('4th'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('campus_map_floor_main_4')));
      await tester.pumpAndSettle();
      expect(painterOf(tester, 'main_4').theme.id, 'main_sky');
      expect(find.text('MAIN - 4'), findsOneWidget);

      // Leaving the building hides its floor row...
      await tester.tap(
        find.byKey(const ValueKey('campus_map_building_workshop')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('campus_map_floor_main_4')),
        findsNothing,
      );
      expect(painterOf(tester, 'workshop_g').theme.id, 'blueprint');

      // ...and coming back resumes the floor that was open.
      await tester.tap(find.byKey(const ValueKey('campus_map_building_main')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('campus_map_canvas_main_4')),
        findsOneWidget,
      );
      expect(find.text('MAIN - 4'), findsOneWidget);
    });

    testWidgets('the laboratory building shows three floor chips', (
      tester,
    ) async {
      await pumpMap(tester);

      await tester.tap(find.byKey(const ValueKey('campus_map_building_lab')));
      await tester.pumpAndSettle();

      for (final id in ['lab_1', 'lab_2', 'lab_3']) {
        expect(
          find.byKey(ValueKey('campus_map_floor_$id')),
          findsOneWidget,
          reason: 'Missing floor chip for $id',
        );
      }
      expect(painterOf(tester, 'lab_1').theme.id, 'lab_circuit');
      expect(find.text('LAB - 1'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('campus_map_floor_lab_2')));
      await tester.pumpAndSettle();
      expect(painterOf(tester, 'lab_2').theme.id, 'lab_hex');
      expect(find.text('LAB - 2'), findsOneWidget);
      expect(find.text('Laboratory Building - 2nd Floor'), findsOneWidget);
    });
  });

  group('Light and Dark Mode', () {
    test('a theme already tuned for the brightness is returned unchanged', () {
      expect(
        identical(
          floorThemeFor(blueprintTheme, Brightness.dark),
          blueprintTheme,
        ),
        isTrue,
      );
      expect(
        identical(
          floorThemeFor(campusGlassTheme, Brightness.light),
          campusGlassTheme,
        ),
        isTrue,
      );
    });

    test('a light floor becomes an obsidian surface in Dark Mode', () {
      final dark = floorThemeFor(campusGlassTheme, Brightness.dark);

      expect(dark.id, campusGlassTheme.id);
      expect(dark.isDarkSurface, isTrue);
      expect(dark.gradient.first.computeLuminance(), lessThan(0.2));
      expect(dark.roomLabel.computeLuminance(), greaterThan(0.6));
      expect(dark.mutedLabel.computeLuminance(), greaterThan(0.4));
      expect(dark.badgeFill.computeLuminance(), lessThan(0.25));
      expect(
        dark.colorFor(RoomCategory.classroom),
        darkCategoryColors[RoomCategory.classroom],
      );
      expect(dark.roomFillOpacity, lessThan(campusGlassTheme.roomFillOpacity));
      // The floor keeps its signature: same pattern and entrance motion.
      expect(dark.backgroundStyle, campusGlassTheme.backgroundStyle);
      expect(dark.entranceStyle, campusGlassTheme.entranceStyle);
    });

    test('a dark floor becomes a frosted surface in Light Mode', () {
      for (final theme in [
        blueprintTheme,
        labCircuitTheme,
        labHexTheme,
        labScanlineTheme,
      ]) {
        final light = floorThemeFor(theme, Brightness.light);
        expect(light.id, theme.id);
        expect(light.isDarkSurface, isFalse, reason: theme.id);
        expect(
          light.gradient.first.computeLuminance(),
          greaterThan(0.75),
          reason: theme.id,
        );
        expect(
          light.roomLabel.computeLuminance(),
          lessThan(0.2),
          reason: theme.id,
        );
        expect(
          light.badgeFill.computeLuminance(),
          greaterThan(0.9),
          reason: theme.id,
        );
        expect(light.categoryColors, lightCategoryColors, reason: theme.id);
        expect(light.backgroundStyle, theme.backgroundStyle, reason: theme.id);
        expect(light.roomRadius, theme.roomRadius, reason: theme.id);
        expect(light.entranceStyle, theme.entranceStyle, reason: theme.id);
      }
    });

    test('the accent keeps its hue family and stays readable', () {
      final lightWorkshop = floorThemeFor(blueprintTheme, Brightness.light);
      expect(lightWorkshop.accent.r, greaterThan(lightWorkshop.accent.b));

      final darkGlass = floorThemeFor(campusGlassTheme, Brightness.dark);
      expect(darkGlass.accent.b, greaterThan(darkGlass.accent.r));

      for (final theme in floorThemes) {
        for (final brightness in Brightness.values) {
          final adapted = floorThemeFor(theme, brightness);
          final contrast =
              (adapted.accent.computeLuminance() -
                      adapted.gradient.first.computeLuminance())
                  .abs();
          expect(
            contrast,
            greaterThan(0.12),
            reason:
                '${theme.id} / ${brightness.name} accent blends into '
                'its background',
          );
        }
      }
    });
  });

  group('CampusMapPage brightness and framing', () {
    Future<void> pumpMap(WidgetTester tester, Brightness brightness) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: Brightness.light),
          darkTheme: ThemeData(brightness: Brightness.dark),
          themeMode: brightness == Brightness.dark
              ? ThemeMode.dark
              : ThemeMode.light,
          home: const CampusMapPage(),
        ),
      );
      await tester.pumpAndSettle();
    }

    FloorPainter painterOn(WidgetTester tester, String floorId) {
      final paint = tester.widget<CustomPaint>(
        find.byKey(ValueKey('campus_map_canvas_$floorId')),
      );
      return paint.painter! as FloorPainter;
    }

    testWidgets('the map follows the app into Dark Mode', (tester) async {
      await pumpMap(tester, Brightness.dark);

      // The workshop is dark by design and stays dark.
      final workshop = painterOn(tester, 'workshop_g');
      expect(workshop.theme.id, 'blueprint');
      expect(workshop.theme.isDarkSurface, isTrue);

      // The main building's light floor is re-tuned instead of glaring white.
      await tester.tap(find.byKey(const ValueKey('campus_map_building_main')));
      await tester.pumpAndSettle();
      final main = painterOn(tester, 'main_g');
      expect(main.theme.id, 'campus_glass');
      expect(main.theme.isDarkSurface, isTrue);
      expect(main.theme.gradient.first.computeLuminance(), lessThan(0.2));
    });

    testWidgets('a dark floor is frosted white in Light Mode', (tester) async {
      await pumpMap(tester, Brightness.light);

      final workshop = painterOn(tester, 'workshop_g');
      expect(workshop.theme.id, 'blueprint');
      expect(workshop.theme.isDarkSurface, isFalse);
      expect(workshop.theme.roomLabel.computeLuminance(), lessThan(0.2));
    });

    testWidgets('no building or floor chip is clipped mid-word', (
      tester,
    ) async {
      await pumpMap(tester, Brightness.light);

      for (final name in ['Workshop', 'Main Building', 'Laboratory Building']) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('campus_map_building_main')));
      await tester.pumpAndSettle();

      for (final label in ['Ground', '1st', '2nd', '3rd', '4th']) {
        expect(find.text(label), findsOneWidget, reason: label);
        final text = tester.widget<Text>(find.text(label));
        expect(text.maxLines, 1);
        expect(text.softWrap, isFalse);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a wide floor is fitted and centred, not left with a void', (
      tester,
    ) async {
      await pumpMap(tester, Brightness.light);

      await tester.tap(find.byKey(const ValueKey('campus_map_building_main')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('campus_map_floor_main_1')));
      await tester.pumpAndSettle();

      final viewer = tester.getRect(find.byType(InteractiveViewer));
      final canvas = tester.getRect(
        find.byKey(const ValueKey('campus_map_canvas_main_1')),
      );

      // The plan fits the viewport on both axes...
      expect(canvas.width, lessThanOrEqualTo(viewer.width + 0.5));
      expect(canvas.height, lessThanOrEqualTo(viewer.height + 0.5));
      // ...and the empty space is split evenly instead of sitting below it.
      expect((canvas.center.dx - viewer.center.dx).abs(), lessThan(1.5));
      expect((canvas.center.dy - viewer.center.dy).abs(), lessThan(1.5));
    });
  });
}
