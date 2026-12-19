// SPDX-FileCopyrightText: 2026 ocr-stabilizer authors
// SPDX-License-Identifier: MIT

import 'package:ocr_stabilizer/ocr_stabilizer.dart';
import 'package:test/test.dart';

/// Hand-rolled Observation<P> bypassing OcrObservation's constructor guard,
/// used to exercise engine-entry validation and lifting of arbitrary
/// Observation implementors.
class _CustomObservation<P> implements Observation<P> {
  @override
  final AbsoluteRect absoluteRect;

  @override
  final CoordinateContext coordinates;

  @override
  final P payload;

  @override
  final String originalText;

  @override
  final PositionConfidence positionConfidence;

  @override
  final TextConfidence textConfidence;

  @override
  final int sourceQuality;

  const _CustomObservation({
    required this.absoluteRect,
    required this.originalText,
    required this.payload,
    this.coordinates = const CoordinateContext.page(),
    this.positionConfidence = PositionConfidence.groundTruth,
    this.textConfidence = TextConfidence.groundTruth,
    this.sourceQuality = 0,
  });
}

/// Hand-rolled Track<P> (not a DefaultTrackedBlock<P>) used to verify that
/// OcrStabilizer preserves all eight Track fields when lifting custom tracks.
class _CustomTrack<P> extends _CustomObservation<P> implements Track<P> {
  @override
  final int observationCount;

  @override
  final Map<int, int> classificationVotes;

  @override
  final CarouselVotes carouselVotes;

  @override
  final Map<String, TextVote> textVotes;

  @override
  final bool isProvisional;

  @override
  final int provisionalCapturesRemaining;

  @override
  final int groupSignature;

  @override
  final bool needsReclassification;

  const _CustomTrack({
    required super.absoluteRect,
    required super.originalText,
    required super.payload,
    super.coordinates,
    super.positionConfidence = PositionConfidence.groundTruth,
    super.textConfidence = TextConfidence.groundTruth,
    super.sourceQuality,
    this.observationCount = 1,
    this.classificationVotes = const {},
    this.carouselVotes = const CarouselVotes.none(),
    this.textVotes = const {},
    this.isProvisional = false,
    this.provisionalCapturesRemaining = 0,
    this.groupSignature = 0,
    this.needsReclassification = false,
  });
}

void main() {
  group('OcrObservation', () {
    test('defaults match Observation / DefaultTrackedBlock semantics', () {
      final obs = OcrObservation<String>(
        absoluteRect: AbsoluteRect.fromLTWH(10, 20, 200, 30),
        originalText: 'Hello world',
        payload: 'tag',
      );
      expect(obs.absoluteRect, AbsoluteRect.fromLTWH(10, 20, 200, 30));
      expect(obs.originalText, 'Hello world');
      expect(obs.payload, 'tag');
      expect(obs.coordinates, const CoordinateContext.page());
      expect(obs.positionConfidence, PositionConfidence.groundTruth);
      expect(obs.textConfidence, TextConfidence.groundTruth);
      expect(obs.sourceQuality, 0);
    });

    test('preserves all explicit non-default fields', () {
      final coords = CoordinateContext.innerScroller(
        top: 120,
        containerId: const ContainerId('feed'),
        scroll: const ScrollContext(scrollY: 400, scrollX: 80),
      );
      final obs = OcrObservation<int>(
        absoluteRect: AbsoluteRect.fromLTWH(1, 2, 300, 40),
        originalText: 'Custom',
        payload: 42,
        coordinates: coords,
        positionConfidence: PositionConfidence.from(0.8),
        textConfidence: TextConfidence.from(0.75),
        sourceQuality: 3,
      );
      expect(obs.coordinates, coords);
      expect(obs.positionConfidence.raw, 0.8);
      expect(obs.textConfidence.raw, 0.75);
      expect(obs.sourceQuality, 3);
      expect(obs.payload, 42);
    });

    test('plain() constructs OcrObservation<Null> usable with void and Null '
        'stabilizers', () {
      final obs = OcrObservation.plain(
        absoluteRect: AbsoluteRect.fromLTWH(10, 100, 200, 30),
        originalText: 'Payload-free',
        positionConfidence: PositionConfidence.from(0.9),
        textConfidence: TextConfidence.from(0.85),
        sourceQuality: 2,
      );
      expect(obs, isA<OcrObservation<Null>>());
      expect(obs.payload, isNull);
      expect(obs.positionConfidence.raw, 0.9);
      expect(obs.textConfidence.raw, 0.85);
      expect(obs.sourceQuality, 2);

      final voidStabilizer = OcrStabilizer<void>();
      final nullStabilizer = OcrStabilizer<Null>();
      final rVoid = voidStabilizer.stabilize([obs]);
      final rNull = nullStabilizer.stabilize([obs]);
      expect(rVoid.stableBlocks.single.originalText, 'Payload-free');
      expect(rNull.stableBlocks.single.originalText, 'Payload-free');
    });

    test('rejects invalid confidences at construction (main and plain)', () {
      final rect = AbsoluteRect.fromLTWH(0, 0, 100, 20);
      for (final bad in [double.nan, -0.01, 1.01, double.infinity]) {
        expect(
          () => OcrObservation<int>(
            absoluteRect: rect,
            originalText: 'x',
            payload: 1,
            positionConfidence: PositionConfidence(bad),
          ),
          throwsArgumentError,
        );
        expect(
          () => OcrObservation<int>(
            absoluteRect: rect,
            originalText: 'x',
            payload: 1,
            textConfidence: TextConfidence(bad),
          ),
          throwsArgumentError,
        );
        expect(
          () => OcrObservation.plain(
            absoluteRect: rect,
            originalText: 'x',
            positionConfidence: PositionConfidence(bad),
          ),
          throwsArgumentError,
        );
        expect(
          () => OcrObservation.plain(
            absoluteRect: rect,
            originalText: 'x',
            textConfidence: TextConfidence(bad),
          ),
          throwsArgumentError,
        );
      }
    });

    test('copyWith updates requested fields and validates confidences', () {
      final base = OcrObservation<String>(
        absoluteRect: AbsoluteRect.fromLTWH(10, 20, 100, 24),
        originalText: 'Original',
        payload: 'p1',
      );
      final updated = base.copyWith(
        absoluteRect: AbsoluteRect.fromLTWH(15, 25, 110, 26),
        originalText: 'Updated',
        payload: 'p2',
        coordinates: const CoordinateContext.viewport(),
        positionConfidence: PositionConfidence.from(0.7),
        textConfidence: TextConfidence.from(0.6),
        sourceQuality: 5,
      );
      expect(updated.absoluteRect, AbsoluteRect.fromLTWH(15, 25, 110, 26));
      expect(updated.originalText, 'Updated');
      expect(updated.payload, 'p2');
      expect(updated.coordinates, const CoordinateContext.viewport());
      expect(updated.positionConfidence.raw, 0.7);
      expect(updated.textConfidence.raw, 0.6);
      expect(updated.sourceQuality, 5);
      // Unchanged copy equals original.
      expect(base.copyWith(), equals(base));
      expect(
        () => base.copyWith(positionConfidence: const PositionConfidence(2.0)),
        throwsArgumentError,
      );

      // Consistent with DefaultTrackedBlock.copyWith: passing payload: null
      // on a nullable P leaves the existing payload unchanged.
      final nullable = OcrObservation<String?>(
        absoluteRect: AbsoluteRect.fromLTWH(10, 20, 100, 24),
        originalText: 'Nullable',
        payload: 'x',
      );
      expect(nullable.copyWith(payload: null).payload, 'x');
    });

    test('value equality, hashCode, cross-generic symmetry, and toString', () {
      final a = OcrObservation<int>(
        absoluteRect: AbsoluteRect.fromLTWH(10, 20, 100, 30),
        originalText: 'Same',
        payload: 7,
        positionConfidence: PositionConfidence.from(0.8),
        textConfidence: TextConfidence.from(0.9),
        sourceQuality: 1,
      );
      final b = OcrObservation<int>(
        absoluteRect: AbsoluteRect.fromLTWH(10, 20, 100, 30),
        originalText: 'Same',
        payload: 7,
        positionConfidence: PositionConfidence.from(0.8),
        textConfidence: TextConfidence.from(0.9),
        sourceQuality: 1,
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a == a.copyWith(originalText: 'Diff'), isFalse);
      expect(
        a == a.copyWith(absoluteRect: AbsoluteRect.fromLTWH(11, 20, 100, 30)),
        isFalse,
      );
      expect(a == a.copyWith(payload: 8), isFalse);
      expect(
        a == a.copyWith(coordinates: const CoordinateContext.viewport()),
        isFalse,
      );
      expect(
        a == a.copyWith(positionConfidence: PositionConfidence.from(0.5)),
        isFalse,
      );
      expect(
        a == a.copyWith(textConfidence: TextConfidence.from(0.5)),
        isFalse,
      );
      expect(a == a.copyWith(sourceQuality: 2), isFalse);

      // Cross-generic symmetry: OcrObservation<Null> vs OcrObservation<void>.
      final plain = OcrObservation.plain(
        absoluteRect: AbsoluteRect.fromLTWH(1, 2, 3, 4),
        originalText: 'hi',
      );
      final voidObs = OcrObservation<void>(
        absoluteRect: AbsoluteRect.fromLTWH(1, 2, 3, 4),
        originalText: 'hi',
        payload: null,
      );
      expect(plain == voidObs, isTrue);
      expect(voidObs == plain, isTrue);
      expect(plain.hashCode, equals(voidObs.hashCode));

      expect(a.toString(), contains('OcrObservation('));
      expect(a.toString(), contains('text="Same"'));
    });
  });

  group('DefaultTrackedBlock.fromObservation', () {
    test('copies all 7 Observation fields and initializes Track state fresh',
        () {
      final coords = CoordinateContext.page(
        scroll: const ScrollContext(scrollY: 120, hzScrollerIndex: 2),
      );
      final obs = OcrObservation<String>(
        absoluteRect: AbsoluteRect.fromLTWH(5, 10, 200, 28),
        originalText: 'Headline',
        payload: 'meta',
        coordinates: coords,
        positionConfidence: PositionConfidence.from(0.85),
        textConfidence: TextConfidence.from(0.92),
        sourceQuality: 4,
      );
      final block = DefaultTrackedBlock<String>.fromObservation(obs);
      expect(block.absoluteRect, obs.absoluteRect);
      expect(block.originalText, obs.originalText);
      expect(block.payload, obs.payload);
      expect(block.coordinates, obs.coordinates);
      expect(block.positionConfidence, obs.positionConfidence);
      expect(block.textConfidence, obs.textConfidence);
      expect(block.sourceQuality, obs.sourceQuality);
      expect(block.observationCount, 1);
      expect(block.classificationVotes, isEmpty);
      expect(block.carouselVotes, const CarouselVotes.none());
      expect(block.textVotes, isEmpty);
      expect(block.isProvisional, isFalse);
      expect(block.provisionalCapturesRemaining, 0);
      expect(block.groupSignature, 0);
      expect(block.needsReclassification, isFalse);
    });

    test('resets Track fields when given an already-tracked block', () {
      final tracked = DefaultTrackedBlock<int>(
        absoluteRect: AbsoluteRect.fromLTWH(0, 0, 100, 20),
        originalText: 'Tracked',
        payload: 9,
        observationCount: 5,
        isProvisional: true,
        provisionalCapturesRemaining: 2,
        groupSignature: 77,
        needsReclassification: true,
      );
      final fresh = DefaultTrackedBlock<int>.fromObservation(tracked);
      expect(fresh.observationCount, 1);
      expect(fresh.isProvisional, isFalse);
      expect(fresh.provisionalCapturesRemaining, 0);
      expect(fresh.groupSignature, 0);
      expect(fresh.needsReclassification, isFalse);
      expect(fresh.originalText, 'Tracked');
      expect(fresh.payload, 9);
    });

    test('validates confidences from custom Observation implementors', () {
      const bad = _CustomObservation<int>(
        absoluteRect: AbsoluteRect(Rect.fromLTWH(0, 0, 100, 20)),
        originalText: 'Bad',
        payload: 1,
        positionConfidence: PositionConfidence(double.nan),
      );
      expect(
        () => DefaultTrackedBlock<int>.fromObservation(bad),
        throwsArgumentError,
      );
    });
  });

  group('OcrStabilizer Observation<P> entry points', () {
    test('stabilize accepts lazy Iterable<Observation<P>> and custom '
        'Observation implementors', () {
      final stabilizer = OcrStabilizer<int>();
      final items = [(text: 'First line', top: 100.0, id: 1), (text: 'Second line', top: 140.0, id: 2)];
      // Pass lazy .map(...) Iterable directly (no .toList()).
      final r1 = stabilizer.stabilize(
        items.map(
          (i) => _CustomObservation<int>(
            absoluteRect: AbsoluteRect.fromLTWH(20, i.top, 200, 24),
            originalText: i.text,
            payload: i.id,
          ),
        ),
      );
      expect(r1.stableBlocks, hasLength(2));
      expect(r1.stableBlocks.every((b) => b.observationCount == 1), isTrue);

      final r2 = stabilizer.stabilize(
        items.map(
          (i) => OcrObservation<int>(
            absoluteRect: AbsoluteRect.fromLTWH(21, i.top + 1, 200, 24),
            originalText: i.text,
            payload: i.id,
          ),
        ),
      );
      expect(r2.stableBlocks, hasLength(2));
      expect(r2.stableBlocks.every((b) => b.observationCount == 2), isTrue);
    });

    test('stabilize validates custom Observation confidences with index context',
        () {
      final stabilizer = OcrStabilizer<int>();
      final batch = <Observation<int>>[
        OcrObservation<int>(
          absoluteRect: AbsoluteRect.fromLTWH(0, 0, 100, 20),
          originalText: 'Valid',
          payload: 1,
        ),
        const _CustomObservation<int>(
          absoluteRect: AbsoluteRect(Rect.fromLTWH(0, 40, 100, 20)),
          originalText: 'Invalid',
          payload: 2,
          textConfidence: TextConfidence(-0.5),
        ),
      ];
      expect(
        () => stabilizer.stabilize(batch),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message.toString(),
            'message',
            contains('observation at index 1'),
          ),
        ),
      );
    });

    test('merge accepts Observation<P> and validates custom Observation with '
        'fresh role', () {
      final stabilizer = OcrStabilizer<int>();
      final first = stabilizer
          .stabilize([
            OcrObservation<int>(
              absoluteRect: AbsoluteRect.fromLTWH(10, 50, 200, 24),
              originalText: 'Merge me',
              payload: 1,
            ),
          ])
          .stableBlocks
          .single;

      final merged = stabilizer.merge(
        OcrObservation<int>(
          absoluteRect: AbsoluteRect.fromLTWH(12, 51, 200, 24),
          originalText: 'Merge me',
          payload: 1,
        ),
        first,
      );
      expect(merged.merged.observationCount, 2);

      const bad = _CustomObservation<int>(
        absoluteRect: AbsoluteRect(Rect.fromLTWH(10, 50, 200, 24)),
        originalText: 'Bad',
        payload: 1,
        positionConfidence: PositionConfidence(1.5),
      );
      expect(
        () => stabilizer.merge(bad, first),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message.toString(),
            'message',
            contains('fresh'),
          ),
        ),
      );
    });

    test('mixed batch passes existing DefaultTrackedBlock through untouched',
        () {
      final stabilizer = OcrStabilizer<int>(
        contextualCheck: (fresh, existing) =>
            fresh.groupSignature != existing.groupSignature,
      );
      stabilizer.stabilize([
        DefaultTrackedBlock<int>(
          absoluteRect: AbsoluteRect.fromLTWH(10, 100, 200, 24),
          originalText: 'Tracked block',
          payload: 1,
          groupSignature: 7,
        ),
        OcrObservation<int>(
          absoluteRect: AbsoluteRect.fromLTWH(10, 160, 200, 24),
          originalText: 'Plain obs',
          payload: 2,
        ),
      ]);

      final r2 = stabilizer.stabilize(<Observation<int>>[
        DefaultTrackedBlock<int>(
          absoluteRect: AbsoluteRect.fromLTWH(10, 100, 200, 24),
          originalText: 'Tracked block',
          payload: 1,
          groupSignature: 9,
        ),
        OcrObservation<int>(
          absoluteRect: AbsoluteRect.fromLTWH(10, 160, 200, 24),
          originalText: 'Plain obs',
          payload: 2,
        ),
      ]);
      expect(r2.invalidatedTexts, ['Tracked block']);
    });

    test('detectGroupingContradictions and detectSplittingContradictions '
        'accept Iterable<OcrObservation<P>>', () {
      // Grouping contradiction: well-observed (>= 3 obs) cached paragraph
      // subdivided by two fresh lines.
      final gStabilizer = OcrStabilizer<void>();
      for (var i = 0; i < 3; i++) {
        gStabilizer.stabilize([
          OcrObservation.plain(
            absoluteRect: AbsoluteRect.fromLTWH(0, 0, 300, 60),
            originalText: 'First sentence second sentence',
          ),
        ]);
      }
      final grouping = gStabilizer.detectGroupingContradictions(
        [
          OcrObservation.plain(
            absoluteRect: AbsoluteRect.fromLTWH(0, 0, 300, 28),
            originalText: 'First sentence',
          ),
          OcrObservation.plain(
            absoluteRect: AbsoluteRect.fromLTWH(0, 32, 300, 28),
            originalText: 'second sentence',
          ),
        ].where((_) => true),
      );
      expect(grouping, hasLength(1));
      expect(grouping.single.type, ContradictionType.grouping);

      // Splitting contradiction: two well-observed (>= 3 obs) cached lines
      // subsumed by one fresh block.
      final sStabilizer = OcrStabilizer<void>();
      for (var i = 0; i < 3; i++) {
        sStabilizer.stabilize([
          OcrObservation.plain(
            absoluteRect: AbsoluteRect.fromLTWH(0, 0, 300, 28),
            originalText: 'First sentence',
          ),
          OcrObservation.plain(
            absoluteRect: AbsoluteRect.fromLTWH(0, 32, 300, 28),
            originalText: 'second sentence',
          ),
        ]);
      }
      final splitting = sStabilizer.detectSplittingContradictions(
        [
          OcrObservation.plain(
            absoluteRect: AbsoluteRect.fromLTWH(0, 0, 300, 60),
            originalText: 'First sentence second sentence',
          ),
        ].where((_) => true),
      );
      expect(splitting, hasLength(1));
      expect(splitting.single.type, ContradictionType.splitting);
    });

    test('custom Track<P> preserves all 8 Track fields in stabilize and merge',
        () {
      final mutableClassVotes = <int, int>{20: 3};
      final mutableTextVotes = <String, TextVote>{
        'customtrack': const TextVote(
          rawText: 'Custom track',
          score: 2.7,
          bestConfidence: 0.95,
        ),
      };
      final customTrack = _CustomTrack<int>(
        absoluteRect: AbsoluteRect.fromLTWH(10, 100, 220, 28),
        originalText: 'Custom track',
        payload: 42,
        observationCount: 5,
        classificationVotes: mutableClassVotes,
        carouselVotes: CarouselVotes.seeded(2),
        textVotes: mutableTextVotes,
        isProvisional: true,
        provisionalCapturesRemaining: 2,
        groupSignature: 7,
        needsReclassification: true,
      );

      final stabilizer = OcrStabilizer<int>(
        contextualCheck: (fresh, existing) =>
            fresh.groupSignature != existing.groupSignature,
      );
      final r1 = stabilizer.stabilize([customTrack]);
      final stored = r1.stableBlocks.single;

      expect(stored.observationCount, 5);
      expect(stored.classificationVotes, {20: 3});
      expect(stored.carouselVotes, CarouselVotes.seeded(2));
      expect(stored.textVotes, {
        'customtrack': const TextVote(
          rawText: 'Custom track',
          score: 2.7,
          bestConfidence: 0.95,
        ),
      });
      expect(stored.isProvisional, isTrue);
      expect(stored.provisionalCapturesRemaining, 2);
      expect(stored.groupSignature, 7);
      expect(stored.needsReclassification, isTrue);

      // Defensive unmodifiable copies isolate engine state from later mutations
      // to the caller's vote maps.
      mutableClassVotes[40] = 9;
      mutableTextVotes['other'] = const TextVote(
        rawText: 'Other',
        score: 1.0,
        bestConfidence: 1.0,
      );
      expect(stored.classificationVotes, {20: 3});
      expect(stored.textVotes.keys, ['customtrack']);

      // Because `isProvisional` was preserved, merging into `stored` enters
      // the provisional-freeze path and decrements remaining captures.
      final frozenOut = stabilizer.merge(
        _CustomTrack<int>(
          absoluteRect: AbsoluteRect.fromLTWH(10, 100, 220, 28),
          originalText: 'Custom track',
          payload: 42,
        ),
        stored,
      );
      expect(frozenOut.merged.isProvisional, isTrue);
      expect(frozenOut.merged.provisionalCapturesRemaining, 1);

      // Re-observing a non-provisional custom Track with a changed
      // groupSignature fires contextualCheck in both merge() and stabilize().
      final ctxStabilizer = OcrStabilizer<int>(
        contextualCheck: (fresh, existing) =>
            fresh.groupSignature != existing.groupSignature,
      );
      final seeded = ctxStabilizer
          .stabilize([
            _CustomTrack<int>(
              absoluteRect: AbsoluteRect.fromLTWH(10, 100, 220, 28),
              originalText: 'Context track',
              payload: 42,
              groupSignature: 7,
            ),
          ])
          .stableBlocks
          .single;
      final changed = _CustomTrack<int>(
        absoluteRect: AbsoluteRect.fromLTWH(10, 100, 220, 28),
        originalText: 'Context track',
        payload: 42,
        groupSignature: 9,
      );
      expect(ctxStabilizer.merge(changed, seeded).contextInvalidated, isTrue);
      expect(
        ctxStabilizer.stabilize([changed]).invalidatedTexts,
        ['Context track'],
      );

      // Invalid confidence on a custom Track still reports index / role.
      const badTrack = _CustomTrack<int>(
        absoluteRect: AbsoluteRect(Rect.fromLTWH(10, 100, 220, 28)),
        originalText: 'Bad track',
        payload: 1,
        positionConfidence: PositionConfidence(double.nan),
      );
      expect(
        () => stabilizer.stabilize([badTrack]),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message.toString(),
            'message',
            contains('observation at index 0'),
          ),
        ),
      );
      expect(
        () => stabilizer.merge(badTrack, stored),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message.toString(),
            'message',
            contains('fresh'),
          ),
        ),
      );
    });
  });
}
