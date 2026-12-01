// test/clefless_test.dart
//
// `Score.clefless`: a staff drawn with no clef and no key signature, as a
// theory exercise shows notes when the clef is the question ("which clef
// makes this a scale?"). What a reader of the page checks:
//
// - no clef glyph and no key-signature accidental anywhere on the staff, on
//   every system of a wrapped score, and none at a key change either;
// - but a clef change is drawn: inside a system, and at a system's start
//   whether the caller or the width breaks there; only the score's own clef
//   is left out;
// - every note sits on the line or space it has under the score's clef (a
//   G4 on the second line, an E4 on the bottom line under treble), and keeps
//   its own accidental;
// - the staff starts at the leading padding: no gap is left where the clef
//   or the key signature would have been;
// - a score that does not ask for it draws its clef and signature as before.

import 'dart:convert';
import 'dart:io';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

import 'support/layout_lint.dart';

late final LayoutSettings settings;

ScoreLayout layoutOf(Score score) =>
    const LayoutEngine().layout(score, settings);

/// Glyphs drawn for the staff itself (clef, signatures), not for a note.
List<GlyphPrimitive> furnitureOf(ScoreLayout layout) => layout.primitives
    .whereType<GlyphPrimitive>()
    .where((g) => g.elementId == null)
    .toList();

/// The glyphs drawn for notes, as (element id, glyph, x, y).
List<(String, String, double, double)> noteGlyphsOf(ScoreLayout layout) => [
      for (final g in layout.primitives.whereType<GlyphPrimitive>())
        if (g.elementId != null)
          (g.elementId!, g.smuflName, g.position.x, g.position.y),
    ];

bool isClef(String name) => name.toLowerCase().contains('clef');

bool isAccidental(String name) => name.startsWith('accidental');

void main() {
  setUpAll(() {
    final source = File('../crisp_notation/assets/smufl/bravura_metadata.json')
        .readAsStringSync();
    settings = LayoutSettings(
      metadata:
          SmuflMetadata.fromJson(jsonDecode(source) as Map<String, Object?>),
    );
  });

  group('a clef-less score', () {
    final treble = Score.simple(
      notes: 'a4:w b4 c5 d5 e5 f5 g#5 a5',
    );
    final clefless = treble.copyWith(clefless: true);

    test('draws no clef glyph and no key signature', () {
      final signed = Score.simple(
        keySignature: const KeySignature(-3),
        timeSignature: const TimeSignature(4, 4),
        notes: 'c4:q d4 e4 f4',
      ).copyWith(clefless: true);
      final layout = layoutOf(signed);
      final furniture = furnitureOf(layout).map((g) => g.smuflName);
      expect(furniture.where(isClef), isEmpty);
      expect(furniture.where(isAccidental), isEmpty,
          reason: 'three flats in the key, none drawn on a clef-less staff');
      // The time signature is not part of the question: it is still drawn.
      expect(furniture.where((n) => n.startsWith('timeSig')), isNotEmpty);
    });

    test('places every note where treble places it', () {
      final layout = layoutOf(
          Score.simple(notes: 'e4:w g4 b4 f5').copyWith(clefless: true));
      final heads = noteGlyphsOf(layout)
          .where((g) => g.$2.startsWith('notehead'))
          .map((g) => g.$4)
          .toList();
      // Under treble: E4 on the bottom line (y 4), G4 on the second line
      // (y 3), B4 on the middle line (y 2), F5 on the top line (y 0).
      expect(heads, [4.0, 3.0, 2.0, 0.0]);
    });

    test('draws the notes exactly as the treble staff does, one clef earlier',
        () {
      final withClef = noteGlyphsOf(layoutOf(treble));
      final without = noteGlyphsOf(layoutOf(clefless));
      final clefAdvance =
          settings.metadata.bBoxOf(SmuflGlyph.gClef).width + settings.clefGap;
      expect(without, hasLength(withClef.length));
      for (var i = 0; i < withClef.length; i++) {
        final (id, glyph, x, y) = withClef[i];
        expect(without[i].$1, id);
        expect(without[i].$2, glyph, reason: 'the G sharp keeps its own sharp');
        expect(without[i].$3, closeTo(x - clefAdvance, 1e-9));
        expect(without[i].$4, y);
      }
      expect(layoutOf(clefless).width,
          closeTo(layoutOf(treble).width - clefAdvance, 1e-9));
    });

    test('starts its first bar at the leading padding', () {
      final layout = layoutOf(clefless);
      expect(layout.measureRegions.first.startX, settings.leadingPadding);
    });

    test('keeps its five staff lines and lints clean', () {
      final layout = layoutOf(clefless);
      final staffLines = layout.primitives
          .whereType<LinePrimitive>()
          .where((l) => l.thickness == settings.staffLineThickness)
          .toList();
      expect(staffLines, hasLength(5));
      expect(lintLayout(layout, settings), isEmpty);
    });

    test('draws no clef and no signature on any system when wrapped', () {
      // Three flats in the key; the notes (C, D, F, G) are not ones it
      // alters, so the staff carries no accidental at all.
      final long = Score.simple(
        keySignature: const KeySignature(-3),
        timeSignature: const TimeSignature(4, 4),
        notes: [for (var i = 0; i < 8; i++) 'c5:q d5 f5 g5'].join(' | '),
      ).copyWith(clefless: true);
      final systems = layoutSystems(long, settings, maxWidth: 40).systems;
      expect(systems.length, greaterThan(1));
      for (final (k, system) in systems.indexed) {
        final glyphs = system.layout.primitives
            .whereType<GlyphPrimitive>()
            .map((g) => g.smuflName);
        expect(glyphs.where(isClef), isEmpty, reason: 'system $k');
        expect(glyphs.where(isAccidental), isEmpty, reason: 'system $k');
      }
      // The first system starts after its time signature only, exactly as
      // the single-line layout does; every later system, which restates no
      // time signature, starts at the leading padding.
      expect(systems.first.layout.measureRegions.first.startX,
          layoutOf(long).measureRegions.first.startX);
      for (final system in systems.skip(1)) {
        expect(
            system.layout.measureRegions.first.startX, settings.leadingPadding);
      }
    });

    test('keeps no room for a key signature either', () {
      // A, B and E are not altered by three sharps, so the three scores
      // draw the same notes with no accidental of their own.
      Score inKey(int fifths) =>
          Score.simple(keySignature: KeySignature(fifths), notes: 'a4:w b4 e5');
      final clefAdvance =
          settings.metadata.bBoxOf(SmuflGlyph.gClef).width + settings.clefGap;
      final signatureWidth =
          layoutOf(inKey(3)).width - layoutOf(inKey(0)).width;
      expect(signatureWidth, greaterThan(0));
      final withClef = layoutOf(inKey(3));
      final without = layoutOf(inKey(3).copyWith(clefless: true));
      expect(without.width,
          closeTo(withClef.width - clefAdvance - signatureWidth, 1e-9));
      expect(without.measureRegions.first.startX, settings.leadingPadding);
    });

    test('draws nothing for a key change: no new signature, no naturals', () {
      final base = Score.simple(notes: 'c4:q d4 e4 f4 | c4 d4 e4 f4');
      final changed = base.copyWith(
        clefless: true,
        keySignature: const KeySignature(2),
        measures: [
          base.measures[0],
          Measure(base.measures[1].elements, keyChange: const KeySignature(-1)),
        ],
      );
      final furniture = furnitureOf(layoutOf(changed)).map((g) => g.smuflName);
      expect(furniture.where(isAccidental), isEmpty);
    });

    test('survives copyWith and transposition, and counts in equality', () {
      expect(clefless.clefless, isTrue);
      expect(clefless.copyWith(measures: clefless.measures).clefless, isTrue);
      expect(clefless.transposedBy(Interval.majorSecond).clefless, isTrue);
      expect(clefless == treble, isFalse);
      expect(clefless.copyWith(clefless: false), treble);
    });

    test('counts in hashCode', () {
      final again = treble.copyWith(clefless: true);
      expect(again, clefless);
      expect(again.hashCode, clefless.hashCode,
          reason: 'equal scores hash alike');
      expect(treble.hashCode, isNot(clefless.hashCode),
          reason: 'only the flag differs');
    });
  });

  group('a clef change in a clef-less score', () {
    // Eight 4/4 bars; [change] puts a clef change on bar [at] (0-based).
    Score eight({int? at, Clef change = Clef.bass, List<int> back = const []}) {
      final score = Score.simple(
        timeSignature: TimeSignature.fourFour,
        notes: 'c4:q d4 e4 f4 | g4:q a4 b4 c5 | c5:q b4 a4 g4 | f4:q e4 d4 c4 |'
            'e4:q f4 g4 a4 | b4:q a4 g4 f4 | e4:q d4 c4 d4 | c4:w',
      );
      final measures = [...score.measures];
      if (at != null) {
        measures[at] = measures[at].copyWith(clefChange: change);
      }
      for (final i in back) {
        measures[i] = measures[i].copyWith(clefChange: Clef.treble);
      }
      return score.copyWith(measures: measures, clefless: true);
    }

    List<GlyphPrimitive> clefsOf(ScoreLayout layout) =>
        layout.primitives.whereType<GlyphPrimitive>().where((g) {
          return isClef(g.smuflName);
        }).toList();

    // The clef change glyph's scale (see `_layoutClefChange`).
    const changeScale = 0.8;

    // Lint and barline checks for every system of [systems].
    void expectClean(Score score, List<SystemLayout> systems) {
      for (final (k, system) in systems.indexed) {
        final closes = k == systems.length - 1;
        final issues = [
          ...lintLayout(system.layout, settings,
              closes: closes, lastMeasure: score.measures[system.lastMeasure]),
          ...barlineMismatches(
              system.layout,
              Score(
                  clef: Clef.treble,
                  measures: score.measures
                      .sublist(system.firstMeasure, system.lastMeasure + 1)),
              settings,
              closes: closes),
        ];
        expect(issues, isEmpty, reason: 'system $k:\n${issues.join('\n')}');
      }
    }

    test('is drawn inside a system, before the bar it changes', () {
      final score = eight(at: 2);
      final layout = layoutOf(score);
      final clefs = clefsOf(layout);
      expect(clefs, hasLength(1));
      expect(clefs.single.smuflName, SmuflGlyph.fClef);
      expect(clefs.single.scale, changeScale);
      expect(
          clefs.single.position.x, greaterThan(layout.measureRegions[1].endX));
      expect(
          clefs.single.position.x, lessThan(layout.measureRegions[2].startX));
      expect(lintLayout(layout, settings), isEmpty);
    });

    test('is drawn at the start of the system a caller-chosen break begins',
        () {
      final score = eight(at: 2);
      final systems = layoutSystems(score, settings,
          maxWidth: 10000, justify: false, systemBreaks: const {2}).systems;
      expect([for (final s in systems) s.firstMeasure], [0, 2]);
      expect(clefsOf(systems[0].layout), isEmpty,
          reason: 'the first system is still clef-less');
      final clefs = clefsOf(systems[1].layout);
      expect(clefs, hasLength(1));
      expect(clefs.single.smuflName, SmuflGlyph.fClef);
      expect(clefs.single.scale, changeScale);
      expect(clefs.single.position.x, settings.leadingPadding);
      expect(clefs.single.position.x,
          lessThan(systems[1].layout.measureRegions.first.startX));
      expectClean(score, systems);
    });

    test('is drawn at the start of the system a width break begins', () {
      final score = eight(at: 3);
      final systems = layoutSystems(score, settings, maxWidth: 50).systems;
      // The width alone breaks before bar 3 here; no break is asked for.
      expect([for (final s in systems) s.firstMeasure], contains(3));
      for (final system in systems) {
        final clefs = clefsOf(system.layout);
        if (system.firstMeasure < 3) {
          expect(clefs, isEmpty, reason: 'before the change');
        } else if (system.firstMeasure == 3) {
          expect(clefs, hasLength(1));
          expect(clefs.single.smuflName, SmuflGlyph.fClef);
          expect(clefs.single.position.x, settings.leadingPadding);
        }
      }
      expectClean(score, systems);
    });

    test('is restated on a later system, and a change back is drawn too', () {
      // Bass from bar 2, a caller's break at 4 (still bass), back to treble
      // at bar 6, where the caller breaks again.
      final score = eight(at: 2, back: [6]);
      final systems = layoutSystems(score, settings,
          maxWidth: 10000, justify: false, systemBreaks: const {4, 6}).systems;
      expect([for (final s in systems) s.firstMeasure], [0, 4, 6]);
      List<String> names(int k) =>
          [for (final g in clefsOf(systems[k].layout)) g.smuflName];
      expect(names(0), [SmuflGlyph.fClef], reason: 'the change inside');
      expect(names(1), [SmuflGlyph.fClef], reason: 'bass still in force');
      expect(names(2), [SmuflGlyph.gClef], reason: 'the change back');
      expectClean(score, systems);
    });

    test(
        'leaves the first system clef-less, and no system draws a clef '
        'while the score\'s own clef is in force', () {
      final score = eight(at: 5);
      final systems = layoutSystems(score, settings,
          maxWidth: 10000, justify: false, systemBreaks: const {2, 5}).systems;
      expect(clefsOf(systems[0].layout), isEmpty);
      expect(clefsOf(systems[1].layout), isEmpty);
      expect(systems[1].layout.measureRegions.first.startX,
          settings.leadingPadding);
      expect([for (final g in clefsOf(systems[2].layout)) g.smuflName],
          [SmuflGlyph.fClef]);
      expectClean(score, systems);
    });
  });

  group('a score that does not ask for it', () {
    test('is not clef-less', () {
      expect(Score.simple(notes: 'c4:q').clefless, isFalse);
    });

    test('draws its clef and key signature as before', () {
      final layout = layoutOf(Score.simple(
        keySignature: const KeySignature(2),
        notes: 'd4:q e4 f#4 g4',
      ));
      final furniture = furnitureOf(layout).map((g) => g.smuflName).toList();
      expect(furniture.where((n) => n == SmuflGlyph.gClef), hasLength(1));
      expect(furniture.where((n) => n == SmuflGlyph.accidentalSharp),
          hasLength(2));
      final clefAdvance =
          settings.metadata.bBoxOf(SmuflGlyph.gClef).width + settings.clefGap;
      expect(layout.measureRegions.first.startX,
          greaterThan(settings.leadingPadding + clefAdvance));
    });

    test(
        'restates its full-size clef and signature on every system, a '
        'clef change at a break included', () {
      // Bass clef, four flats; a change to treble on bar 2, where the caller
      // breaks. With its clef, the second system opens with a full-size
      // treble clef and the signature, and draws no small change clef.
      final base = Score.simple(
        clef: Clef.bass,
        keySignature: const KeySignature(-4),
        timeSignature: const TimeSignature(3, 4),
        notes: 'c3:q d3 g3 | f3:h. | c4:q d4 g4 | c4:h.',
      );
      final measures = [...base.measures];
      measures[2] = measures[2].copyWith(clefChange: Clef.treble);
      for (final score in [
        base.copyWith(measures: measures),
        base.copyWith(measures: measures, clefless: false),
      ]) {
        final systems = layoutSystems(score, settings,
            maxWidth: 10000, justify: false, systemBreaks: const {2}).systems;
        expect(systems, hasLength(2));
        for (final (k, system) in systems.indexed) {
          final furniture = furnitureOf(system.layout);
          final clefs = [
            for (final g in furniture)
              if (isClef(g.smuflName)) g
          ];
          expect(clefs, hasLength(1), reason: 'system $k');
          expect(clefs.single.smuflName,
              k == 0 ? SmuflGlyph.fClef : SmuflGlyph.gClef);
          expect(clefs.single.scale, 1.0, reason: 'a full-size leading clef');
          expect(clefs.single.position.x, settings.leadingPadding);
          expect(
              furniture.where((g) => g.smuflName == SmuflGlyph.accidentalFlat),
              hasLength(4),
              reason: 'system $k restates the signature');
        }
      }
    });
  });
}
