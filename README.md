# ocr_stabilizer

**Stop live OCR overlays from flickering, jittering, and duplicating.**

Feed per-frame boxes from **ML Kit**, **Tesseract**, **Apple Vision**,
**PaddleOCR**, or live DOM text extraction into `OcrStabilizer`. It tracks
text-block identity across noisy captures, damps box jitter without lagging
behind real scrolls or layout reflows, votes out single-frame OCR typos, and
deduplicates overlapping hits.

Pure Dart (Flutter and server-side), one dependency (`meta`), no internal
clock, and no warm-up: every block is usable on its **first** capture and
refined on subsequent ones ([timing model](doc/TIMING_MODEL.md)).

![Demo: raw per-frame ML Kit boxes jittering on the left; the same stream stabilized on the right](https://raw.githubusercontent.com/Abdallah01/ocr-stabilizer/9e8df3f/doc/media/stabilizer-demo-mlkit.gif)

*Real **ML Kit** output on a Galaxy S25 (14 captures under micro-scrolls, same
drawing rule on both panels). Left: raw per-frame ML Kit boxes. Right:
`OcrStabilizer` defaults + `missedFrames: 2`.
**[Try the interactive browser replay demo →](https://abdallah01.github.io/ocr-stabilizer/)**
· [Tesseract twin GIF](https://raw.githubusercontent.com/Abdallah01/ocr-stabilizer/6d6c04a/doc/media/stabilizer-demo.gif)
· [On-device corpus & provenance](doc/replay/validation/2026-08-mlkit-on-device/)*

## Installation

```yaml
dependencies:
  ocr_stabilizer: ^3.1.0
```

## Quick start

```dart
import 'package:ocr_stabilizer/ocr_stabilizer.dart';

// Construct once per capture stream — defaults are the tuned configuration.
final stabilizer = OcrStabilizer<void>();

// Every capture: wrap your OCR boxes, pass them in, render what comes back.
final result = stabilizer.stabilize(
  ocrBoxes.map((box) => OcrObservation.plain(
    absoluteRect: AbsoluteRect.fromLTRB(box.left, box.top, box.right, box.bottom),
    originalText: box.text,
  )),
);

for (final block in result.stableBlocks) {
  renderOverlay(text: block.originalText, rect: block.absoluteRect.raw);
}
```

Runnable version: [`example/example.dart`](example/example.dart) (or
[`example/telemetry_example.dart`](example/telemetry_example.dart) for band
fallback & telemetry).

### Using `google_mlkit_text_recognition` in Flutter

```dart
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:ocr_stabilizer/ocr_stabilizer.dart';

final stabilizer = OcrStabilizer<void>();

List<DefaultTrackedBlock<void>> onMlKitFrame(RecognizedText recognized) {
  final result = stabilizer.stabilize(
    recognized.blocks.map((block) {
      final b = block.boundingBox;
      return OcrObservation.plain(
        absoluteRect: AbsoluteRect.fromLTRB(b.left, b.top, b.right, b.bottom),
        originalText: block.text,
      );
    }),
  );
  return result.stableBlocks;
}
```

Convert `block.absoluteRect.raw` back to Flutter's `ui.Rect` with the
two-line extension under [Platform support](#platform-support).

### Attaching translations or custom payloads

Need to carry a translation, font style, or ID with each block? Parameterize
`OcrStabilizer<MyPayload>()` and use `OcrObservation<MyPayload>`:

```dart
final stabilizer = OcrStabilizer<MyPayload>();

final result = stabilizer.stabilize(
  ocrBoxes.map((r) => OcrObservation<MyPayload>(
    absoluteRect: AbsoluteRect(r.rect),
    originalText: r.text,
    payload: r.payload, // opaque — the engine preserves it without reading it
  )),
);
```

## Why not just smooth boxes with an EMA?

| Problem in live OCR | What naive smoothing does | What `ocr_stabilizer` does |
|---|---|---|
| **Scrolls & layout reflows** | Boxes lag behind when content shifts together | Detects shared translations (`StepResponse.coherentShift`) and re-anchors the moving group while damping individual jitter |
| **Single-frame OCR typos** | Cache misses flicker or trigger redundant re-translation | Fuzzy text matching + confidence-weighted text voting keep identity stable and promote the cleanest reading |
| **Overlapping / split boxes** | Duplicate overlays stack on top of each other | Spatial NMS deduplicates each frame; nested-fragment matching lets a single re-seen line confirm its host paragraph |
| **Raw line fragments (CJK/prose)** | Line-by-line boxes break sentence translation | Optional [`ParagraphGrouper`](doc/API_REFERENCE.md#paragraphgrouper-v120) clusters lines into paragraphs via Otsu gap thresholding |

## Going deeper

### Level 1 — defaults and coordinates

- **Start with the defaults.** `OcrStabilizer()` with no arguments is the
  validated configuration ([evidence & corpora](doc/README.md)). Reach for
  `StabilizerConfig` only when you have a measured reason.
- **Confidences are optional.** They default to ground truth (`1.0`). Pass
  `positionConfidence: PositionConfidence.from(x)` or
  `textConfidence: TextConfidence.from(x)` if your OCR engine reports them.
- **Coordinates: most users should use `CoordinateContext.page()`.** It is the
  default, so omit `coordinates` unless you have independently scrolling or
  fixed/sticky elements:

  | My OCR comes from... | Use |
  |---|---|
  | A normal page, document, or camera frame | `CoordinateContext.page()` (the default — omit it) |
  | A horizontal carousel / slider child | `CoordinateContext.page(scroll: ...)` — page coords + carousel index |
  | An element inside its own VERTICALLY scrolling container | `CoordinateContext.innerScroller(top:, containerId:, scroll:)` |
  | A fixed / sticky element | `CoordinateContext.viewport(stickyFallback:)` |
  | Not sure yet | `CoordinateContext.page()` |

- **Capture rate.** Built for event-driven capture streams (scroll-settle
  screenshots, camera polling, DOM re-extraction); validated extensively at
  ~1–2 captures/sec (a design target, not a hard limit).

### Level 2 — observations, tracks, and signals

You pass in **observations**; the engine maintains **tracks**.

- **`Observation<T>`** (7 getters): what you supply per capture — rect, text,
  coordinates, confidences, source quality, payload. `OcrObservation<P>` (and
  `OcrObservation.plain`) is the immutable implementation for `OcrStabilizer`.
- **`Track<T>`** (+8 getters): observation plus engine state — observation
  count, text/classification/carousel votes, provisional status.
  `OcrStabilizer` maintains `DefaultTrackedBlock<P>` tracks and returns them
  in `result.stableBlocks`.
- **Optional result signals:** `result.coherentShift` (detected shared
  translation), `result.identityTurnover` (merged / admitted / retained /
  dropped census), `result.transformEstimate` (observed isotropic scale +
  translation), `result.invalidatedTexts` (when text voting promotes a new
  winner), and `result.wellObservedTexts` (`observationCount >= 3` hint for
  long-term translation caching). Ignore them until you need them
  ([observing decisions](doc/OBSERVING_DECISIONS.md)).

### Level 3 — tuning levers or a custom `Track`

- **Tuning a lever** (e.g. retaining blocks across 2 missed frames to stop
  blinking under transient occlusion):

  ```dart
  final stabilizer = OcrStabilizer<MyPayload>(
    config: const StabilizerConfig(
      retention: RetentionConfig(missedFrames: 2),
    ),
  );
  ```

- **Custom persistent state on blocks:** implement `Track<P>` and construct
  `StabilizationEngine<MyBlock, MyPayload>(merger: (existing, fresh, merge) =>
  existing.copyWith(...))` directly. `OcrStabilizer<P>` is a thin subclass of
  `StabilizationEngine<DefaultTrackedBlock<P>, P>` with identical behavior.
  See the [API reference](doc/API_REFERENCE.md).

## How it works

```
   your app -- OCR boxes --> ocr_stabilizer (identity · matching · position · dedup · retention)
                                     |
                                     v  stable blocks (this capture)
                             ParagraphGrouper (optional; takes OcrBlocks)
                                     |
                                     v  translation / rendering
```

Each `stabilize()` call runs five deterministic steps:

1. **Dedups the capture** — noise filter, position+text key dedup, spatial
   non-maximum suppression within the batch.
2. **Matches** each fresh observation to a tracked block — text similarity
   first, with an optional band-relaxed second pass for single-frame OCR flips
   ([band fallback](doc/BAND_FALLBACK.md)) and nested-fragment confirmation.
3. **Decides the step response** — when a batch of blocks moves together
   (a real layout reflow) the group re-anchors instead of being damped as
   per-block jitter (`StepResponse.coherentShift`, the default;
   [calibration](doc/COHERENT_SHIFT_CALIBRATION.md)).
4. **Merges** — drift-corrected, agreement-weighted position merge; text and
   classification votes; position and text confidence.
5. **Retains or drops** unmatched tracked blocks (`missedFrames`) and rebuilds
   the spatial index.

## Core components

The types on the common path, in the order you meet them:

| Type | Purpose |
|------|---------|
| `OcrStabilizer<P>` | Common entry point: `stabilize(observations)` per capture with tuned defaults |
| `OcrObservation<P>` | Per-capture input (`OcrObservation.plain(...)` when you carry no payload) |
| `StabilizationResult<DefaultTrackedBlock<P>>` | `stableBlocks` to render, plus optional `coherentShift` / `identityTurnover` / `transformEstimate` signals |
| `CoordinateContext` | `page()` (default), `innerScroller(...)`, `viewport(...)` |

Everything else — `StabilizerConfig`, `ParagraphGrouper`,
`StabilizationEngine`, `DriftTracker`, `SpatialBlockIndex`, `BandFallback` —
is documented by tier in the [API reference](doc/API_REFERENCE.md).

## Platform support

Pure Dart — no Flutter SDK dependency. Runs in Flutter apps on every platform,
server-side Dart, and CLI pipelines.

Geometry uses the package's own `Rect` / `Offset` / `Size` types
(member-compatible with `dart:ui`'s). In Flutter, convert at the render
boundary:

```dart
import 'dart:ui' as ui;
import 'package:ocr_stabilizer/ocr_stabilizer.dart';

extension RectToUi on Rect {
  ui.Rect toUi() => ui.Rect.fromLTRB(left, top, right, bottom);
}

extension UiToRect on ui.Rect {
  Rect toStabilizer() => Rect.fromLTRB(left, top, right, bottom);
}
```

Debug diagnostics are opt-in: pass `debugLogger: print` to
`BlockClassifierService` or `DriftTracker` (silent by default; anomaly events
such as non-finite inputs or throwing callbacks are delivered in every build
mode).

`SubmapMembership` and `ClassificationInput` allow adapting different capture
sources:

| Platform | SubmapMembership | ClassificationInput |
|----------|-----------------|-------------------|
| WebView | `CssSubmapMembership` (default) | `CaptureSnapshotAdapter` (app-side) |
| PDF | Custom (page-based submaps) | Custom (page geometry) |
| Camera | Custom (frame regions) | Custom (camera frame) |

## Docs

| Page | What it answers |
|---|---|
| [`doc/CONTRACT.md`](doc/CONTRACT.md) | Package guarantees, explicit non-goals, and consumer-configurable levers — each with its enforcing test |
| [`doc/API_REFERENCE.md`](doc/API_REFERENCE.md) | Every public type, tiered by whether you normally instantiate it |
| [`doc/OBSERVING_DECISIONS.md`](doc/OBSERVING_DECISIONS.md) | Reading `coherentShift`, `identityTurnover`, and `transformEstimate` |
| [`doc/TIMING_MODEL.md`](doc/TIMING_MODEL.md) | Render at first sight, refine on re-sight |
| [`doc/BAND_FALLBACK.md`](doc/BAND_FALLBACK.md) | Band-relaxed second matching pass and adoption flow |
| [`doc/COHERENT_SHIFT_CALIBRATION.md`](doc/COHERENT_SHIFT_CALIBRATION.md) | Optional `coherentShiftFloorPx` calibration recipe |
| [`doc/DESIGN_DECISIONS.md`](doc/DESIGN_DECISIONS.md) | Deliberate trade-offs and known limits |
| [`doc/RELEASE_NOTES.md`](doc/RELEASE_NOTES.md) | Narrative "what's new" per release (exact log in [`CHANGELOG.md`](CHANGELOG.md)) |
| [`doc/README.md`](doc/README.md) | Validation corpora, benchmarks, and the replay tool |

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for dev setup, conventions, and the
release flow.
