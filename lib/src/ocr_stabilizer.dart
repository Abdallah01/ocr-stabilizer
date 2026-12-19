// SPDX-FileCopyrightText: 2026 ocr-stabilizer authors
// SPDX-License-Identifier: MIT

import 'default_tracked_block.dart';
import 'internal/confidence_validation.dart';
import 'observation.dart';
import 'ocr_observation.dart';
import 'stabilization_engine.dart';
import 'stabilization_result.dart';
import 'text_vote.dart';
import 'track.dart';

/// The common path (#170): a [StabilizationEngine] over
/// [DefaultTrackedBlock]s with the merger already wired, accepting any
/// [Observation] (such as [OcrObservation]) on input.
///
/// ```dart
/// final stabilizer = OcrStabilizer<MyPayload>();
///
/// // Each capture:
/// final result = stabilizer.stabilize(
///   ocrResults.map((r) => OcrObservation<MyPayload>(
///     absoluteRect: AbsoluteRect(r.rect),
///     originalText: r.text,
///     payload: r.payload,
///   )),
/// );
/// for (final block in result.stableBlocks) {
///   render(block.originalText, block.absoluteRect);
/// }
/// ```
///
/// One generic parameter — your payload type — and no `merger` callback:
/// for [DefaultTrackedBlock] that callback is always
/// `existing.applyMerge(merge)`, so this class supplies it. [stabilize],
/// [merge], [detectGroupingContradictions], and
/// [detectSplittingContradictions] accept any [Observation] (including
/// [OcrObservation] and [DefaultTrackedBlock]):
///
/// - Existing [DefaultTrackedBlock] instances pass through unchanged.
/// - Other [Track] implementations are lifted into [DefaultTrackedBlock]s
///   preserving all eight `Track` state fields alongside the seven
///   `Observation` fields (use [StabilizationEngine] directly if you need your
///   own custom `Track` subtype returned).
/// - Plain [Observation]s (such as [OcrObservation]) are lifted via
///   [DefaultTrackedBlock.fromObservation].
///
/// Everything else is inherited unchanged, and every [StabilizationEngine]
/// constructor option is forwarded, so a caller who later needs a custom
/// `Track` type moves to [StabilizationEngine] with no behaviour change — the
/// two are equivalent capture for capture (`test/ocr_stabilizer_test.dart`
/// pins that).
///
/// Start with the defaults. The configuration is the escape hatch:
///
/// ```dart
/// OcrStabilizer<MyPayload>(
///   config: StabilizerConfig(retention: RetentionConfig(missedFrames: 2)),
/// );
/// ```
class OcrStabilizer<P> extends StabilizationEngine<DefaultTrackedBlock<P>, P> {
  /// Every parameter is optional and forwarded verbatim to
  /// [StabilizationEngine.new]; see that constructor for what each does.
  OcrStabilizer({
    super.config,
    super.driftTracker,
    super.spatialIndex,
    super.submapMembership,
    super.contextualCheck,
  }) : super(merger: (existing, _, merge) => existing.applyMerge(merge));

  /// Stabilize a batch of fresh observations against the tracked model.
  ///
  /// Accepts any [Iterable] of [Observation] (e.g. `ocrResults.map(...)` of
  /// [OcrObservation]s, or an existing `List<DefaultTrackedBlock<P>>`).
  /// Existing [DefaultTrackedBlock] instances pass through untouched; other
  /// [Track] implementations are lifted with their `Track` fields preserved;
  /// plain [Observation] implementations are lifted via
  /// [DefaultTrackedBlock.fromObservation].
  ///
  /// Throws [ArgumentError] if any observation carries an invalid (NaN,
  /// infinite, or out-of-range) `positionConfidence` or `textConfidence`.
  @override
  StabilizationResult<DefaultTrackedBlock<P>> stabilize(
    Iterable<Observation<P>> freshBlocks,
  ) =>
      super.stabilize(_liftAll(freshBlocks, validateWithIndex: true));

  /// Merge a single fresh [Observation] into an [existing] tracked block.
  ///
  /// If [fresh] is already a [DefaultTrackedBlock], it passes through
  /// untouched; otherwise it is validated (with `'fresh'` context) and lifted
  /// into a [DefaultTrackedBlock] (preserving `Track` fields if [fresh]
  /// implements [Track], or using [DefaultTrackedBlock.fromObservation] for a
  /// plain [Observation]).
  @override
  MergeOutput<DefaultTrackedBlock<P>> merge(
    Observation<P> fresh,
    DefaultTrackedBlock<P> existing, {
    bool trackDrift = true,
  }) =>
      super.merge(_liftOne(fresh, role: 'fresh'), existing,
          trackDrift: trackDrift);

  /// Detect grouping contradictions for a batch of fresh observations.
  @override
  List<ContradictionEvent<DefaultTrackedBlock<P>>> detectGroupingContradictions(
    Iterable<Observation<P>> freshBlocks,
  ) =>
      super.detectGroupingContradictions(_liftAll(freshBlocks));

  /// Detect splitting contradictions for a batch of fresh observations.
  @override
  List<ContradictionEvent<DefaultTrackedBlock<P>>>
      detectSplittingContradictions(
    Iterable<Observation<P>> freshBlocks,
  ) =>
          super.detectSplittingContradictions(_liftAll(freshBlocks));

  static DefaultTrackedBlock<P> _toTrackedBlock<P>(
    Observation<P> observation,
  ) {
    if (observation is DefaultTrackedBlock<P>) return observation;
    if (observation is Track<P>) {
      return DefaultTrackedBlock<P>(
        absoluteRect: observation.absoluteRect,
        payload: observation.payload,
        coordinates: observation.coordinates,
        originalText: observation.originalText,
        positionConfidence: observation.positionConfidence,
        textConfidence: observation.textConfidence,
        sourceQuality: observation.sourceQuality,
        observationCount: observation.observationCount,
        classificationVotes:
            Map<int, int>.unmodifiable(observation.classificationVotes),
        carouselVotes: observation.carouselVotes,
        textVotes: Map<String, TextVote>.unmodifiable(observation.textVotes),
        isProvisional: observation.isProvisional,
        provisionalCapturesRemaining: observation.provisionalCapturesRemaining,
        groupSignature: observation.groupSignature,
        needsReclassification: observation.needsReclassification,
      );
    }
    return DefaultTrackedBlock<P>.fromObservation(observation);
  }

  static DefaultTrackedBlock<P> _liftOne<P>(
    Observation<P> observation, {
    String? role,
  }) {
    if (observation is DefaultTrackedBlock<P>) return observation;
    assertConfidenceRange(
      'positionConfidence',
      observation.positionConfidence.raw,
      prefix: role,
    );
    assertConfidenceRange(
      'textConfidence',
      observation.textConfidence.raw,
      prefix: role,
    );
    return _toTrackedBlock(observation);
  }

  static List<DefaultTrackedBlock<P>> _liftAll<P>(
    Iterable<Observation<P>> observations, {
    bool validateWithIndex = false,
  }) {
    if (observations is List<DefaultTrackedBlock<P>>) return observations;
    final lifted = <DefaultTrackedBlock<P>>[];
    var index = 0;
    for (final obs in observations) {
      if (obs is DefaultTrackedBlock<P>) {
        lifted.add(obs);
      } else {
        if (validateWithIndex) {
          final prefix = 'observation at index $index';
          assertConfidenceRange(
            'positionConfidence',
            obs.positionConfidence.raw,
            prefix: prefix,
          );
          assertConfidenceRange(
            'textConfidence',
            obs.textConfidence.raw,
            prefix: prefix,
          );
        }
        lifted.add(_toTrackedBlock(obs));
      }
      index++;
    }
    return lifted;
  }
}
