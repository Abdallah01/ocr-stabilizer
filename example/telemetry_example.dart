// SPDX-FileCopyrightText: 2026 ocr-stabilizer authors
// SPDX-License-Identifier: MIT

// ignore_for_file: avoid_print

import 'package:ocr_stabilizer/ocr_stabilizer.dart';

/// Advanced telemetry example: observe band-fallback counters
/// ([BandFallbackMode.observeOnly]) and per-capture decision signals
/// (`identityTurnover`, `coherentShift`, `transformEstimate`).
///
/// The recommended adoption flow for band fallback is: ship with `off`
/// (default), flip to [BandFallbackMode.observeOnly] to read counters in
/// production captures, then commit to [BandFallbackMode.admit] once the
/// ratios justify it. Note that [BandFallbackStats.matchesAdmitted] stays at
/// zero in `observeOnly` by construction.
void main() {
  final engine = OcrStabilizer<void>(
    config: StabilizerConfig(
      matching: MatchingConfig(
        bandFallback:
            const BandFallbackConfig(mode: BandFallbackMode.observeOnly),
      ),
    ),
  );

  // First capture: two text blocks observed.
  final batch1 = [
    _obs(text: 'Hello world', left: 10, top: 100, width: 200, height: 30),
    _obs(text: 'Goodbye', left: 10, top: 150, width: 150, height: 30),
  ];
  final result1 = engine.stabilize(batch1);
  print('Capture 1: ${result1.stableBlocks.length} stable blocks');

  // Second capture: same text at slightly different positions (OCR jitter).
  final batch2 = [
    _obs(text: 'Hello world', left: 12, top: 102, width: 200, height: 30),
    _obs(text: 'Goodbye', left: 11, top: 149, width: 150, height: 30),
  ];
  final result2 = engine.stabilize(batch2);
  print('Capture 2: ${result2.stableBlocks.length} stable blocks');
  print('  ${result2.identityTurnover}');
  print('  coherent shift: ${result2.coherentShift ?? 'none'}');
  print('  transform: ${result2.transformEstimate ?? 'none'}');

  for (final block in result2.stableBlocks) {
    print(
      '  "${block.originalText}" at '
      '(${block.absoluteRect.left.toStringAsFixed(1)}, '
      '${block.absoluteRect.top.toStringAsFixed(1)}) '
      'observations=${block.observationCount}',
    );
  }

  final s = engine.bandStats;
  print('Band stats —\n'
      '  primary admits=${s.primaryMatchesAdmitted}\n'
      '  primary misses=${s.primaryMatchesRejected}\n'
      '  candidates considered=${s.candidatesConsidered}\n'
      '  band would-admit=${s.bandMatchesIdentified}\n'
      '  rejected obs-floor=${s.rejectedCandidateFloor}\n'
      '  rejected spatial=${s.rejectedSpatial}\n'
      '  rejected text-band=${s.rejectedTextBand}\n'
      '  matches admitted=${s.matchesAdmitted}');
}

OcrObservation<Null> _obs({
  required String text,
  required double left,
  required double top,
  required double width,
  required double height,
}) {
  return OcrObservation.plain(
    absoluteRect: AbsoluteRect.fromLTWH(left, top, width, height),
    originalText: text,
  );
}
