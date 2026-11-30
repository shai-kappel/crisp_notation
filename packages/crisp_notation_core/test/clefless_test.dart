// test/clefless_test.dart
//
// `Score.clefless`: a staff drawn with no clef and no key signature, as a
// theory exercise shows notes when the clef is the question ("which clef
// makes this a scale?"). What a reader of the page checks:
//
// - no clef glyph and no key-signature accidental anywhere on the staff, on
//   every system of a wrapped score, and none at a key change either;
// - every note sits on the line or space it has under the score's clef (a
//   G4 on the second line, an E4 on the bottom line under treble), and keeps
//   its own accidental;
// - the staff starts at the leading padding: no gap is left where the clef
//   would have been, so the music begins exactly one clef advance earlier;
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

    test('draws no clef on any system when wrapped', () {
      final long = Score.simple(
        timeSignature: const TimeSignature(4, 4),
        notes: [for (var i = 0; i < 8; i++) 'c5:q d5 e5 f5'].join(' | '),
      ).copyWith(clefless: true);
      final systems = layoutSystems(long, settings, maxWidth: 40).systems;
      expect(systems.length, greaterThan(1));
      for (final system in systems) {
        final furniture = furnitureOf(system.layout).map((g) => g.smuflName);
        expect(furniture.where(isClef), isEmpty);
        expect(system.layout.measureRegions.first.startX,
            greaterThanOrEqualTo(settings.leadingPadding));
      }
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

    test('lays out identically to one that sets clefless: false', () {
      final score = Score.simple(
        clef: Clef.bass,
        keySignature: const KeySignature(-4),
        timeSignature: const TimeSignature(3, 4),
        notes: 'c3:q d3 e3 | f3:h.',
      );
      final explicit = Score(
        clef: score.clef,
        clefless: false,
        keySignature: score.keySignature,
        timeSignature: score.timeSignature,
        measures: score.measures,
      );
      final a = layoutOf(score);
      final b = layoutOf(explicit);
      expect(b.width, a.width);
      expect(b.primitives.map((p) => p.toString()).toList(),
          a.primitives.map((p) => p.toString()).toList());
    });
  });
}
