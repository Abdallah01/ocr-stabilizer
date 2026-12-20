// SPDX-FileCopyrightText: 2026 ocr-stabilizer authors
// SPDX-License-Identifier: MIT

// ignore_for_file: avoid_print

import 'package:ocr_stabilizer/ocr_stabilizer.dart';

/// Minimal zero-config example: stabilize two jittered OCR captures with
/// [OcrStabilizer] and [OcrObservation.plain].
///
/// For band-fallback telemetry and per-capture decision signals
/// (`identityTurnover`, `coherentShift`, `transformEstimate`), see
/// `example/telemetry_example.dart`.
void main() {
  // Construct once per capture stream. Defaults are the tuned configuration.
  final stabilizer = OcrStabilizer<void>();

  // Capture 1: two text blocks detected. Usable immediately on frame 1.
  final capture1 = stabilizer.stabilize([
    OcrObservation.plain(
      absoluteRect: AbsoluteRect.fromLTWH(10, 100, 200, 30),
      originalText: 'Hello world',
    ),
    OcrObservation.plain(
      absoluteRect: AbsoluteRect.fromLTWH(10, 150, 150, 30),
      originalText: 'Goodbye',
    ),
  ]);
  print('Capture 1: ${capture1.stableBlocks.length} blocks');

  // Capture 2: the same blocks with 2-3 px OCR jitter and a single-char flip.
  // The engine matches them to their existing tracks, damps the jitter, and
  // keeps observation history without spawning duplicates.
  final capture2 = stabilizer.stabilize([
    OcrObservation.plain(
      absoluteRect: AbsoluteRect.fromLTWH(13, 102, 200, 30),
      originalText: 'Hello wor1d',
      textConfidence: TextConfidence.from(0.7),
    ),
    OcrObservation.plain(
      absoluteRect: AbsoluteRect.fromLTWH(11, 148, 150, 30),
      originalText: 'Goodbye',
    ),
  ]);

  print('Capture 2: ${capture2.stableBlocks.length} stable blocks');
  for (final block in capture2.stableBlocks) {
    print(
      '  "${block.originalText}" at '
      '(${block.absoluteRect.left.toStringAsFixed(1)}, '
      '${block.absoluteRect.top.toStringAsFixed(1)}) '
      'observations=${block.observationCount}',
    );
  }
}
