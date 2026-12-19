// SPDX-FileCopyrightText: 2026 ocr-stabilizer authors
// SPDX-License-Identifier: MIT

import 'package:meta/meta.dart';

import 'internal/confidence_validation.dart';
import 'observation.dart';
import 'types/absolute_rect.dart';
import 'types/confidence_types.dart';
import 'types/coordinate_context.dart';

/// A concrete, immutable [Observation] for feeding fresh captures into
/// [OcrStabilizer].
///
/// Carries only the 7 per-capture input fields (rect, text, payload,
/// coordinate frame, confidences, source quality) — none of the engine's
/// accumulated `Track` state (observation counts, vote histograms,
/// provisional flags). Pass instances directly to `OcrStabilizer.stabilize`:
///
/// ```dart
/// final stabilizer = OcrStabilizer<MyPayload>();
/// final result = stabilizer.stabilize(
///   ocrResults.map((r) => OcrObservation<MyPayload>(
///     absoluteRect: AbsoluteRect(r.rect),
///     originalText: r.text,
///     payload: r.payload,
///   )),
/// );
/// ```
///
/// When your capture stream does not attach a custom payload, use
/// [OcrObservation.plain] with `OcrStabilizer<void>()` or
/// `OcrStabilizer<Null>()`:
///
/// ```dart
/// final stabilizer = OcrStabilizer<void>();
/// final result = stabilizer.stabilize([
///   OcrObservation.plain(
///     absoluteRect: AbsoluteRect.fromLTWH(10, 100, 200, 30),
///     originalText: 'Hello world',
///   ),
/// ]);
/// ```
@immutable
class OcrObservation<P> implements Observation<P> {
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

  /// Creates an observation for a single captured block.
  ///
  /// [absoluteRect], [originalText], and [payload] are required.
  /// [coordinates] defaults to [CoordinateContext.page]; confidences default
  /// to ground truth ([PositionConfidence.groundTruth] /
  /// [TextConfidence.groundTruth]); [sourceQuality] defaults to `0`.
  ///
  /// Throws [ArgumentError] if [positionConfidence] or [textConfidence] is
  /// not a finite double in `[0.0, 1.0]` — enforced in release builds as well
  /// as debug.
  OcrObservation({
    required this.absoluteRect,
    required this.originalText,
    required this.payload,
    this.coordinates = const CoordinateContext.page(),
    this.positionConfidence = PositionConfidence.groundTruth,
    this.textConfidence = TextConfidence.groundTruth,
    this.sourceQuality = 0,
  }) {
    assertConfidenceRange('positionConfidence', positionConfidence.raw);
    assertConfidenceRange('textConfidence', textConfidence.raw);
  }

  /// Creates a payload-free observation (`OcrObservation<Null>`).
  ///
  /// Assignable to both `Observation<void>` and `Observation<Null>`, so it
  /// plugs directly into `OcrStabilizer<void>()` or `OcrStabilizer<Null>()`
  /// without passing `payload: null`.
  ///
  /// Throws [ArgumentError] if [positionConfidence] or [textConfidence] is
  /// not a finite double in `[0.0, 1.0]`.
  static OcrObservation<Null> plain({
    required AbsoluteRect absoluteRect,
    required String originalText,
    CoordinateContext coordinates = const CoordinateContext.page(),
    PositionConfidence positionConfidence = PositionConfidence.groundTruth,
    TextConfidence textConfidence = TextConfidence.groundTruth,
    int sourceQuality = 0,
  }) =>
      OcrObservation<Null>(
        absoluteRect: absoluteRect,
        originalText: originalText,
        payload: null,
        coordinates: coordinates,
        positionConfidence: positionConfidence,
        textConfidence: textConfidence,
        sourceQuality: sourceQuality,
      );

  /// Returns a copy with the specified fields replaced.
  ///
  /// When [P] is nullable, passing `payload: null` leaves the current
  /// [payload] unchanged (consistent with `DefaultTrackedBlock.copyWith`);
  /// construct a new [OcrObservation] to clear a nullable payload to `null`.
  OcrObservation<P> copyWith({
    AbsoluteRect? absoluteRect,
    CoordinateContext? coordinates,
    P? payload,
    String? originalText,
    PositionConfidence? positionConfidence,
    TextConfidence? textConfidence,
    int? sourceQuality,
  }) =>
      OcrObservation<P>(
        absoluteRect: absoluteRect ?? this.absoluteRect,
        originalText: originalText ?? this.originalText,
        payload: payload ?? this.payload,
        coordinates: coordinates ?? this.coordinates,
        positionConfidence: positionConfidence ?? this.positionConfidence,
        textConfidence: textConfidence ?? this.textConfidence,
        sourceQuality: sourceQuality ?? this.sourceQuality,
      );

  /// Value equality across all seven [Observation] fields.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OcrObservation &&
          other.absoluteRect == absoluteRect &&
          other.coordinates == coordinates &&
          other.payload == payload &&
          other.originalText == originalText &&
          other.positionConfidence == positionConfidence &&
          other.textConfidence == textConfidence &&
          other.sourceQuality == sourceQuality;

  @override
  int get hashCode => Object.hash(
        absoluteRect,
        coordinates,
        payload,
        originalText,
        positionConfidence,
        textConfidence,
        sourceQuality,
      );

  @override
  String toString() => 'OcrObservation('
      'rect=$absoluteRect, '
      'text="$originalText", '
      'coordinates=$coordinates, '
      'posConf=${positionConfidence.raw}, '
      'textConf=${textConfidence.raw}, '
      'sourceQuality=$sourceQuality, '
      'payload=$payload)';
}
