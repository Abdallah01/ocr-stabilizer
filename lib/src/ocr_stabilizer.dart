// SPDX-FileCopyrightText: 2026 ocr-stabilizer authors
// SPDX-License-Identifier: MIT

import 'default_tracked_block.dart';
import 'internal/confidence_validation.dart';
import 'observation.dart';
import 'ocr_observation.dart';
import 'stabilization_engine.dart';
import 'stabilization_result.dart';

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
/// [OcrObservation] and [DefaultTrackedBlock]), lifting plain observations
/// into first-observation [DefaultTrackedBlock]s while passing existing
/// [DefaultTrackedBlock] instances through unchanged. Everything else is
/// inherited unchanged, and every [StabilizationEngine] constructor option is
/// forwarded, so a caller who later needs a custom `Track` type moves to
/// [StabilizationEngine] with no behaviour change — the two are equivalent
/// capture for capture (`test/ocr_stabilizer_test.dart` pins that).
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
  /// [Observation] implementations are lifted via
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
  /// via [DefaultTrackedBlock.fromObservation].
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
    return DefaultTrackedBlock<P>.fromObservation(observation);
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
        lifted.add(DefaultTrackedBlock<P>.fromObservation(obs));
      }
      index++;
    }
    return lifted;
  }
}
