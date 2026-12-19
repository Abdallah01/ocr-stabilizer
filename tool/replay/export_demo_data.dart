// SPDX-FileCopyrightText: 2026 ocr-stabilizer authors
// SPDX-License-Identifier: MIT

// Exports real ocr_stabilizer engine output across three committed validation
// streams into `docs/demo-data.json` for the interactive GitHub Pages replay
// demo (`docs/index.html`).
//
// Usage: dart run tool/replay/export_demo_data.dart [out.json]
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:ocr_stabilizer/ocr_stabilizer.dart';

import 'src/capture_stream.dart';
import 'src/replay_session.dart';

double _round1(double v) => (v * 10).roundToDouble() / 10;

List<double> _encodeRect(AbsoluteRect rect) {
  final r = rect.raw;
  return [_round1(r.left), _round1(r.top), _round1(r.right), _round1(r.bottom)];
}

Map<String, Object?> _encodeBlock(ReplayBlock b) => {
      'r': _encodeRect(b.absoluteRect),
      't': b.originalText,
      'n': b.observationCount,
    };

Map<String, Object?> _runArm(
  CaptureStream stream, {
  required String id,
  required String label,
  required String note,
  required int missedFrames,
  required StepResponse stepResponse,
  required bool useTrackedState,
}) {
  final engine = StabilizationEngine<ReplayBlock, Object>(
    merger: (existing, fresh, m) => existing.applyMerge(m),
    config: StabilizerConfig(
      merge: const MergeConfig(
        positionModel: PositionMergeModel.agreementWeighted,
      ),
      stepResponse: StepResponseConfig(mode: stepResponse),
      retention: RetentionConfig(missedFrames: missedFrames),
    ),
  );
  final viewport = stream.viewport;
  if (viewport != null) {
    engine.updateViewport(
      viewportWidth: viewport.width,
      viewportHeight: viewport.height,
    );
  }
  final buckets = BucketPolicyApplier(engine, BucketPolicy.auto);
  final frames = <Map<String, Object?>>[];

  for (final batch in stream.batches) {
    buckets.beforeBatch(batch);
    final result = engine.stabilize(batch.blocks);
    final shown = useTrackedState
        ? engine.spatialIndex.allBlocks.toList()
        : result.stableBlocks;
    final cs = result.coherentShift;
    final to = result.identityTurnover;
    frames.add({
      'cap': batch.captureId,
      'blocks': [for (final b in shown) _encodeBlock(b)],
      'turnover': {
        'm': to.merged,
        'a': to.admitted,
        'r': to.retained,
        'd': to.dropped,
      },
      if (cs != null)
        'shift': {
          'dx': _round1(cs.translation.dx),
          'dy': _round1(cs.translation.dy),
          'members': cs.memberCount,
          'adopted': cs.adoptedCount,
          'src': cs.decidedBy.name,
        },
    });
  }

  return {
    'id': id,
    'label': label,
    'note': note,
    'missedFrames': missedFrames,
    'stepResponse': stepResponse.name,
    'frames': frames,
  };
}

Map<String, Object?> _exportDataset({
  required String id,
  required String title,
  required String subtitle,
  required String sourcePath,
  required List<double> focusRegion,
  required List<
      ({
        String id,
        String label,
        String note,
        int missedFrames,
        StepResponse stepResponse,
        bool useTrackedState,
      })> arms,
  int? maxFrames,
}) {
  final parsed = CaptureStream.parse(File(sourcePath).readAsLinesSync());
  final batches = maxFrames == null || parsed.batches.length <= maxFrames
      ? parsed.batches
      : parsed.batches.sublist(0, maxFrames);
  final stream = CaptureStream(
    batches: batches,
    events: parsed.events,
    schemaVersion: parsed.schemaVersion,
    skippedLines: parsed.skippedLines,
    viewport: parsed.viewport,
  );

  var minX = double.infinity;
  var minY = double.infinity;
  var maxX = double.negativeInfinity;
  var maxY = double.negativeInfinity;

  final rawFrames = <Map<String, Object?>>[];
  for (final batch in stream.batches) {
    final blocks = <Map<String, Object?>>[];
    for (final b in batch.blocks) {
      final r = b.absoluteRect.raw;
      if (r.left < minX) minX = r.left;
      if (r.top < minY) minY = r.top;
      if (r.right > maxX) maxX = r.right;
      if (r.bottom > maxY) maxY = r.bottom;
      blocks.add(_encodeBlock(b));
    }
    rawFrames.add({'cap': batch.captureId, 'blocks': blocks});
  }

  final exportedArms = [
    for (final arm in arms)
      _runArm(
        stream,
        id: arm.id,
        label: arm.label,
        note: arm.note,
        missedFrames: arm.missedFrames,
        stepResponse: arm.stepResponse,
        useTrackedState: arm.useTrackedState,
      ),
  ];

  // Expand bounds to include stabilized rects too.
  for (final arm in exportedArms) {
    final frames = arm['frames'] as List<Object?>;
    for (final frame in frames) {
      final blocks = (frame as Map<String, Object?>)['blocks'] as List<Object?>;
      for (final block in blocks) {
        final r = (block as Map<String, Object?>)['r'] as List<Object?>;
        minX = math.min(minX, (r[0] as num).toDouble());
        minY = math.min(minY, (r[1] as num).toDouble());
        maxX = math.max(maxX, (r[2] as num).toDouble());
        maxY = math.max(maxY, (r[3] as num).toDouble());
      }
    }
  }

  return {
    'id': id,
    'title': title,
    'subtitle': subtitle,
    'source': sourcePath,
    'focusRegion': focusRegion,
    'bounds': {
      'minX': _round1(minX),
      'minY': _round1(minY),
      'maxX': _round1(maxX),
      'maxY': _round1(maxY),
    },
    'raw': rawFrames,
    'arms': exportedArms,
  };
}

void main(List<String> args) {
  final outPath = args.isNotEmpty ? args.first : 'docs/demo-data.json';

  final datasets = [
    _exportDataset(
      id: 'mlkit-dwell',
      title: 'ML Kit — Galaxy S25 (real device)',
      subtitle:
          '14 real on-device ML Kit captures under scripted micro-scrolls. '
          'Watch raw boxes scatter and blink on the left while tracked boxes lock steady on the right.',
      sourcePath: 'doc/replay/validation/2026-08-mlkit-on-device/dwell.jsonl',
      maxFrames: 14,
      focusRegion: [10, 140, 370, 980],
      arms: [
        (
          id: 'retention2',
          label: 'Defaults + missedFrames: 2',
          note: 'Tracked overlay state (same config as the README hero GIF).',
          missedFrames: 2,
          stepResponse: StepResponse.coherentShift,
          useTrackedState: true,
        ),
        (
          id: 'defaults',
          label: 'Pure defaults (missedFrames: 0)',
          note: 'Zero-config OcrStabilizer() per-capture stableBlocks.',
          missedFrames: 0,
          stepResponse: StepResponse.coherentShift,
          useTrackedState: false,
        ),
      ],
    ),
    _exportDataset(
      id: 'reflow-pushdown',
      title: 'Dynamic Reflow — Coherent Shift vs Naive Damping',
      subtitle:
          'A banner pushes the lower blocks down together at frame 7. '
          'Compare StepResponse.coherentShift (default) against StepResponse.damp (naive EMA lag).',
      sourcePath: 'doc/replay/validation/2026-08-dynamic-reflow/pushdown.jsonl',
      maxFrames: 12,
      focusRegion: [40, 760, 1020, 1950],
      arms: [
        (
          id: 'coherent',
          label: 'StepResponse.coherentShift (default)',
          note:
              'Detects the shared translation (+310 px) and re-anchors the moving slab immediately.',
          missedFrames: 0,
          stepResponse: StepResponse.coherentShift,
          useTrackedState: false,
        ),
        (
          id: 'damp',
          label: 'StepResponse.damp (naive smoothing)',
          note:
              'Treats the real layout shift as individual jitter — boxes visibly lag behind.',
          missedFrames: 0,
          stepResponse: StepResponse.damp,
          useTrackedState: false,
        ),
      ],
    ),
    _exportDataset(
      id: 'tesseract-jitter',
      title: 'Tesseract — Noisy Jitter Dwell',
      subtitle:
          '12 synthetic cross-engine Tesseract captures with continuous per-frame box scatter.',
      sourcePath:
          'doc/replay/validation/2026-08-tesseract-matrix/ocr-jitter-dwell.jsonl',
      maxFrames: 12,
      focusRegion: [40, 830, 1040, 1630],
      arms: [
        (
          id: 'retention2',
          label: 'Defaults + missedFrames: 2',
          note: 'Tracked overlay state across noisy captures.',
          missedFrames: 2,
          stepResponse: StepResponse.coherentShift,
          useTrackedState: true,
        ),
        (
          id: 'defaults',
          label: 'Pure defaults (missedFrames: 0)',
          note: 'Zero-config OcrStabilizer() per-capture stableBlocks.',
          missedFrames: 0,
          stepResponse: StepResponse.coherentShift,
          useTrackedState: false,
        ),
      ],
    ),
  ];

  final outFile = File(outPath);
  outFile.parent.createSync(recursive: true);
  outFile.writeAsStringSync(
    jsonEncode({
      'generator': 'tool/replay/export_demo_data.dart',
      'datasets': datasets,
    }),
  );
  final kb = (outFile.lengthSync() / 1024).toStringAsFixed(1);
  stdout.writeln('Exported ${datasets.length} datasets -> $outPath ($kb KB)');
}
