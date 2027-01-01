# tzurat_hadaf

A Flutter package that displays a page of the Vilna Talmud ("tzurat hadaf") from the
tzurat-hadaf page data format, version 1. It reads the page database, lays the page out
exactly as the data lays it out, and paints it as vector text:
sharp at any zoom, recolorable for dark mode, with hit testing, text selection, search highlighting
(decorations) and a layout export for redrawing pages elsewhere (vector PDF).

The package is generic: no app-specific code, no state-management dependency.

## The data format

The contract is [`doc/DAF-FORMAT.md`](doc/DAF-FORMAT.md):
one SQLite file (`tzurat_hadaf.db`) with a `meta`, a `tract` and a `page` table; each page is one
JSON object compressed as a plain zstd frame. The page JSON lists the positioned elements of the
page (lines, headings, the header) with their runs of text. The display program measures with its
own fonts and redoes only the font-dependent decisions (squeeze, justification, loose margin lines,
heading fit).

This package reads database version 1 and page versions 1 and 2 (2: a page with diagrams). It refuses a
database whose `meta.version`, or a page whose `v`, is anything else. It ignores keys, flags and class tokens it
does not know, as the format requires, so a host should check the renderer version an edition needs
(`dafRendererSupports`, under Versions below) before it shows its pages.

## Fonts

The package bundles **no fonts**; licensing them is the host's business. Register them in the host
(pubspec `fonts:` or `FontLoader`) and pass the family names through `DafFonts`. The defaults:

| role | default family | fonts used in measurement |
|---|---|---|
| square (Gemara, headings; weights 400 and 700) | `OTVilna` | OT Vilna Regular / Bold |
| Rashi script (weights 400 and 700) | `MekorotRashi` | Mekorot SemiBold / Bold |
| title (header, drop words, `cap`) | `RommTitle` | Romm Vilna Title |
| fallback | `RommVilna`, `FrankRuhl` | Romm Vilna, Frank Ruhl Libre |

The Rashi-script lines of the data are fitted to the letter widths of Mekorot SemiBold (the `df` squeeze of each
line assumes its advances). Another Rashi font, or another weight, draws narrower or wider letters, and the
difference goes into the gaps between the words. Mekorot SemiBold's baseline in a line box one em high is
0.80017 em: register it with `withMetrics` (below) or `copyWith(rashiBaseline: 0.80017)`.

`DafFonts` also carries the metrics the layout needs: the square font's size adjustment (`size-adjust`, 0.862)
and the baseline of each font in a line box one em high (0.8017, 0.8175, 0.758333 em). The defaults
belong to the fonts above. If the host ships another version of a font (or another font), derive the
baselines from the fonts it actually loads, so the lines stay where the data places them:

```dart
final bytes = await rootBundle.load('assets/fonts/OTVilna-Regular.otf');  // the same bytes you register
final fonts = const DafFonts().withMetrics(
  square: DafFontMetrics.fromFontData(bytes.buffer.asUint8List()),
  rashi: DafFontMetrics.fromFontData(rashiBytes),
  title: DafFontMetrics.fromFontData(titleBytes),
);
final style = DafStyle(fonts: fonts);
```

`DafFontMetrics.fromFontData` reads the font tables by the usual rules (OS/2 typo metrics when the font sets
USE_TYPO_METRICS, else hhea; win metrics if hhea is empty), and `baseline()` applies the line box rule
`(1 - (A + D)) / 2 + A` with the square font's size-adjust. For the fonts above it gives the
defaults exactly (the 8 fixtures render pixel for pixel the same). `DafFonts.withProbedMetrics()` measures
the registered families through the engine instead (a probe paragraph); it agrees for these fonts, but the
font-file route is the exact one for fonts whose tables disagree (OT Vilna Regular's hhea
descent is 0.40 em, its typo descent 0.25 em). `DafFonts.copyWith` sets single values.

```yaml
flutter:
  fonts:
    - family: OTVilna
      fonts:
        - asset: assets/fonts/OTVilna-Regular.otf
          weight: 400
        - asset: assets/fonts/OTVilna-Bold.otf
          weight: 700
    - family: RommTitle
      fonts: [{asset: assets/fonts/RommVilna-Title.otf}]
    - family: MekorotRashi
      fonts:
        - asset: assets/fonts/Mekorot-SemiBold.ttf
          weight: 400
        - asset: assets/fonts/Mekorot-Bold.ttf
          weight: 700
    - family: RommVilna
      fonts: [{asset: assets/fonts/RommVilna-Regular.ttf}]
    - family: FrankRuhl
      fonts: [{asset: assets/fonts/FrankRuhlLibre.ttf}]
```

### Fonts a page names

A content generator that lays out its pages with other fonts names them in the page key `fonts`, role by role
(`{"square": "Romm Vilna", "rashi": "Mekorot-Regular"}`). The names are the generator's and the host's to agree
on; the package does not interpret them. The host lists the fonts it has under those names in `DafStyle.faces`,
each a `DafFace` with its registered family and its baseline (from the font file, with `DafFace.fromMetrics`):

```dart
final style = DafStyle(
  faces: {
    'Romm Vilna': DafFace.fromMetrics('RommVilna', DafFontMetrics.fromFontData(rommBytes)),
  },
);
```

A page is drawn with the faces it names that the host has (`DafStyle.fontsFor(page)`); a role it does not name,
or names with a font the host lacks, keeps `DafStyle.fonts`. Such a page may not keep its measured line widths:
`DafStyle.missingFaces(page)` lists the missing names, so the host can decline the page or warn instead.
A page without `fonts` lays out exactly as before.

An element may carry its own `fonts` of the same shape (for example `{"rashi": "Mekorot-Medium"}` on a line set
smaller): its roles replace the page's for that element only (`DafStyle.fontsFor(page, element)`), with the same
fallback, and `missingFaces` reports its missing names too. The element is measured and drawn with them.

A page can also define its own names in the page key `faces` (`DafPage.faces`, since 0.11.0): each is a
`DafPageFace` with the name of a font the host has (`font`), and optionally its whole size adjustment (`size`,
0.5–2) and OpenType `features`. A name in `fonts` is looked up there first, and then in `DafStyle.faces`. The
page's `size` replaces the `sizeAdjust` of the host's `DafFace` and is not multiplied by it, and the baseline
follows it; without `size` the host's value stays. So the host registers each font file once, under one name, and
pages use it at any size.
A `DafFace` can have `features` of its own; a page's `features` are added to them and replace the same tags.

## Usage

```dart
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

final db = DafDatabase.open('/path/to/tzurat_hadaf.db'); // checks meta format/version
final refs = db.allPages();                              // tractates in order, pages in order

final cache = DafPageCache.forDatabase(db, refs,
    style: const DafStyle(), radius: 1);                 // current ± 1 page prepared ahead
cache.focus(0);

final controller = TransformationController();
final viewport = DafViewport(controller: controller);   // optional: culling + zoom snapshots

// in build():
ListenableBuilder(
  listenable: cache,
  builder: (context, _) {
    final page = cache.peek(index);
    if (page == null) return const CircularProgressIndicator();
    return LayoutBuilder(builder: (context, c) {
      viewport.viewportSize = c.biggest;                 // the viewer's size
      final w = c.maxWidth;
      return InteractiveViewer(
        transformationController: controller,
        constrained: false,
        maxScale: 10,
        child: SizedBox(
          width: w,
          height: w * page.size.height / page.size.width,
          child: DafPageView(page: page, viewport: viewport),
        ),
      );
    });
  },
);

// on page flip:
cache.focus(newIndex);

// dark mode (rebuilds the cached pages; nothing is inverted):
cache.style = DafStyle.dark;
```

Without the cache:

```dart
final page = await db.loadPage(tract, stem);   // decompress + parse off the UI isolate
final prepared = DafPreparedPage.prepare(page);  // UI isolate: layout + paragraphs
// ... DafPageView(page: prepared) ...
prepared.dispose();
```

## API

**Model** (`DafPage`, `DafPageFace`, `DafElement`, `DafRun`, `DafRunSource`, `DafTextSource`)
- `DafPage.fromJson(map)` / `DafPage.fromJsonBytes(bytes)`: pure parsers, usable in any isolate.
- `DafPage.toJson()` writes that JSON back. `DafPage.copyWith`, `DafElement.copyWith` and `DafRun.copyWith`
  replace the fields given and keep all others (including ones added in later versions); a host that changes
  the text builds the new page with them, e.g. `page.copyWith(elements: [for (final e in page.elements)
  e.copyWith(runs: [for (final r in e.runs) r.copyWith(text: transform(r.text))])])`. They cannot clear a field
  to null. Since 0.13.0 they refuse, like the parsers, values of `runStyles`, `scaleX` and `spaces` that no page
  may have. The parsers throw `DafVersionException` for a version other than 1 or 2 (2: a page with diagrams) and
  `DafFormatException` for malformed data.
- `DafElement` keeps every key of the format (`classes` in order, `right`, `left`, `top`, `width`,
  `height`, `fontSize`, `borderWidth`, `textAlign`, `justifyContent`, `dataW`, `dataF`, `ink`,
  `short`, `runs`); `text` is the concatenation of its runs. Since 0.11.0: `natural` (letters at their natural
  width), `gaps` (the only spaces that widen when justified), `rows` and `pitch` (the rows of a heading) and `isRule` (a
  separator line). `gaps` and `rows` are offsets into `text`: a host that replaces the runs with text of other
  lengths must replace them too. Since 0.13.0: `scaleX` (`sx`, the horizontal scale of a natural line) and `spaces` (the
  width of each of its spaces, ignored when a host's text has another number of them).
- `DafPage.runStyles`: named looks of runs (`DafRunStyle`: `font`, `size`, `rise`, `scaleX`, `track`, `gap`). A run
  takes one by its name in `DafRun.flags`. `DafStyle.missingFaces` reports the fonts they name too, and
  `DafStyle.faceFor(page, name)` gives the host's face for such a name.
- `DafPage.faces`: the page's own font names (`DafPageFace`: `font`, `size`, `features`; see Fonts). The page's
  table of `styles` is resolved when it is read: each element has its final values, and `toJson()` writes them on
  the elements, so a page with `styles` comes back equivalent but not byte for byte the same.
- `DafRun.source` is the run's anchor (`DafRunSource`: `sourceIndex`, `firstWord`, `sourceWords`, `textWords`).
  `sourceWords` is the number of source words it stands for, or null when the anchor does not give it. `textWords`
  is the number of words printed, set only when the print differs from the source (an anchor of four numbers);
  `differs` is then true, also when the two counts are equal. `sourceWords` 0 is an insertion before the word
  `firstWord`.
- `DafRun.unsourced`: the page says explicitly (`null`) that the run was reviewed and has no official source. It is
  false for a run that was not classified; `source` is null in both.
- `DafRun.target`: index into `DafPage.sourceDetails` of the text the run refers to, or null. The `title` and
  `ref` of that `DafTextSource` identify the line; `lineIndex` is a hint. A target is not a source:
  `rangesForSource`, `sourcesForRange` and `selectedSources` do not see it. `DafRun.anchored` builds a run with
  any of these fields.

**Database** (`DafDatabase`)
- `DafDatabase.open(path, {decompressor})`: read-only; checks `meta.format == 'tzurat-hadaf-page'`,
  `meta.version == '1'`, `meta.compression == 'zstd'`.
- `tracts` (by `ord`), `pages(tract)` (by `ord`), `allPages()`, `pageBlob(tract, page)`,
  `loadPage(tract, page)` / `load(ref)`, `meta`, `close()`.
- `decodePageBlob(frame, {decompressor})`: zstd frame to `DafPage`, off the UI isolate.
- The default decompressor is `package:zstandard` (it runs in its own isolate). Pass your own
  `DafDecompressor` to use another zstd binding.

**Layout and painting**
- `DafLayout.decide(page, {style, layoutWidth})`: the font-dependent decisions (per-kind squeeze from
  the median `df` clamped to 0.85–1.1; a Rashi-script line that does not fit first narrows its word
  spaces, down to 0.6 of the font's space, and only then is squeezed; on a page with a `stretch` above 1
  (`DafPage.stretch`, capped at `kDafMaxLetterStretch` = 1.05), a justified line narrower than its target
  first stretches its letters by up to that factor of its usual width, with scaleX never above
  max(`df` squeeze, `stretch`), and the word spaces take the rest; without `stretch` justification uses word
  spacing only; on a page with a `rashiEm` below 1 (`DafPage.rashiEm`, clamped to `kDafMinRashiEm` = 0.5–1),
  the `rashi` runs of a square-script line, other than `small`, `mk` and `cap` runs, are measured and drawn at
  that factor of the line's size; on a page with a `track` above 0 (`DafPage.track`, clamped to 0–`kDafMaxTrack`
  = 0.08 em), a justified line narrower than its target first adds letter spacing between the letters of each
  word, up to that many em of each run's size, then stretches its letters (`stretch`), and the word spaces take
  the rest; only Hebrew letters without marks that follow a letter of the same word are spaced, so nikud and
  ta'amim stay on their letters; centered/single/drop-word/ragged lines; loose margin lines, justified up to
  a word gap of 1.25 em and right-aligned beyond it; heading fit).
  An element can override the page budget with `track` (`DafElement.track`, clamped to
  0–`kDafMaxElementTrack` = 0.5 em); zero disables it locally, absent or null inherits the page budget.
  This changes only the budget of the existing justification path; a non-null value requires renderer 0.9.0.
- `DafLayout.squeezedLines`: the lines squeezed below `kDafSqueezeFloor` (0.92) of their usual width
  (`DafSqueezedLine`: element, scaleX, squeeze), for finding line breaks in the data that need fixing.
  The floor does not limit the squeeze: a line always stays inside its target width, unless it is `natural`.
- `DafLayout.overflowLines`: the `natural` lines and headings that are wider than their place. They are drawn at
  their full width, not squeezed, so a check of the pages can find them here.
- `DafPreparedPage.fromLayout(layout)` / `DafPreparedPage.prepare(page, {style, layoutWidth})`:
  one `ui.Paragraph` per element, or one per row of a heading with `rows`, and one more per reference mark and per
  run whose style has a `rise`, an `sx` or a `gap`. Must
  run on the UI isolate; do it outside the frame (the cache does). Call `dispose()` when done.
- Pages are laid out at `layoutWidth` (default `kDafLayoutWidth` = 1000 logical px) and drawn
  scaled to the widget's size.
- `DafPageView(page: prepared, {viewport, scaleSnapshot, semanticsLabel, semanticsIncludeText, decorations})`: a leaf
  render object; takes the available width (and fits into a bounded height), paints paper, frame and
  text. It is a repaint boundary and stays sharp under transforms.
- Accessibility: with `semanticsLabel` (e.g. the tractate and page) the page view is one semantics node
  with that label (right-to-left); `semanticsIncludeText: true` adds a child node per selection stream
  (the gemara, each commentary, each margin note) and per diagram, over its lines' boxes, in the page
  data's order (`DafPreparedPage.semanticsBlocks`). Without either it adds no semantics, as before.
- `DafPreparedPage.prepareDrawing()` / `recordSome(budgetMicros)`: records the text as a few pictures
  (48 lines each) ahead of the frame, so painting the page replays them. Recording text is the
  expensive part of a paint under Impeller (2.4–3.6 ms per flip frame on the test machine, against
  0.4–0.6 ms to replay); the cache does it in the background, under Impeller only (under Skia it
  costs ~70 MB of peak memory for 1 ms). `isDrawingPrepared`, `recordMicros`,
  `DafPreparedPage.replayRecordedDrawing` (measurement switch).
- `paintPage(canvas, dst, {visible, decorations})` / `paintContent(canvas, {visible})`: with `visible`, only the
  lines whose ink can reach it are drawn (`lastPaintedCount`, `lastPaintUsedRecording`).

**Painting only what is visible, and zooming** (`DafViewport`, `DafScaleSnapshot`)
- `DafViewport({controller, childOffset, scaleSettleDelay})` tells the page view which part of it is on
  screen: give it the `InteractiveViewer`'s `TransformationController` and set `viewportSize` (or call
  `update(visibleRect:, scale:)` yourself). It notices scale changes by itself (pinch, wheel, animated
  zoom): `scaling` is true until the scale has been still for `scaleSettleDelay` (200 ms).
- Culling: with a viewport, the page view paints the visible part grown by half its size on each side
  (`RenderDafPage.paintedRect`), and repaints only when the view leaves that part or zooms in another
  4× (area 16×). With most of the page visible it replays the recorded drawing.
- The page view's layer is marked as changing, so Skia's raster cache keeps no bitmap of the page (that
  bitmap, at 8×, was the memory peak); `RenderDafPage.rasterCacheMaxScale` (default 0) tunes it.
- `DafScaleSnapshot.never` (default) / `always` / `auto` (= always under Impeller): while the scale keeps
  changing (two or more changes; a single jump such as a reset on page flip does not count), show a
  snapshot image of the visible part (up to 2× the screen resolution, at most 8 MP and 4096 px a side;
  retaken when the zoom passes its resolution or the view leaves it), then repaint sharp vector text when
  the scale settles. Opt-in: it makes a pinch nearly free to raster (below), but costs up to ~650 MB of
  transient memory under Impeller on Windows, and the text is soft until the gesture ends. Tuning:
  `RenderDafPage.snapshotOversample`, `snapshotMaxPixels`, `snapshotMaxSide`; `snapshotCount`,
  `showsSnapshot`, `DafViewport.scaleChangeCount`.

**Prefetch** (`DafPageCache`)
- `DafPageCache(length:, loader:, style:, layoutWidth:, radius:, maxPages:, sliceMicros:, urgentSliceMicros:,
  recordDrawing:, taskRunner:)` or `.forDatabase(db, refs, ...)`.
- The current page (and any page asked for with `get`) is prepared first, in slices of at most
  `urgentSliceMicros` (8 ms) run back to back, so a frame can run between two of them; the neighbours wait
  until it is ready.
- `focus(i)`: prepares `i` now and its neighbours (nearest first, forward before backward) in the
  background: load off the UI isolate, then decide, build and (under Impeller, or `recordDrawing: true`)
  record, in slices of at most `sliceMicros` (4 ms). A frame that is already scheduled (the flip
  itself) goes first, so a flip never waits behind preparation work. Pages leaving the window are
  disposed after the next frame.
- Slices run through `taskRunner` (`DafTaskRunner`, default: a plain event-loop task). They make
  progress while animations run and never spin; the cache no longer uses `scheduleTask(Priority.idle)`,
  which waited (in a `Timer.run` loop) as long as any animation was registered and hung widget tests.
- Budget: at most `budget` = `maxPages ?? 2 * radius + 1` pages are held; the farthest from the current
  page go first. A visible range (`focusRange`) larger than the budget is cut to the budget around the
  current page. `preparedCount`, `estimatedBytes` (see Memory below).
- `style = ...` rebuilds every cached page, but `peek(i)` keeps returning the old page until its new
  version is ready (`isStale(i)`), so a theme switch does not flicker. When only the colors or
  `showPageBorder` change, each page keeps its layout and only its paragraphs are built again.
- `peek(i)`, `get(i)` (a future), `errors`, notifies listeners.
- `DafPreparedPage.heldParagraphCount`, `estimatedBytes`, `kDafBytesPerParagraph`.

**Style** (`DafStyle`, `DafFonts`, `DafFontMetrics`): `paper` and `ink` colors, `DafStyle.dark` preset,
fonts; `DafFonts.copyWith`, `withMetrics`, `withProbedMetrics`, `rashiSizeAdjust` and `titleSizeAdjust`
(`size-adjust` for those roles, default 1.0 like `squareSizeAdjust` = 0.862 for the square font);
`DafFontMetrics.fromFontData`, `probe`, `baseline({sizeAdjust})` (see Fonts).

**Hit testing** (page coordinates = logical px at `layoutWidth`)
- `hitTest(point, {stream, nearest})` returns `DafHit(element, run, offset, runOffset, isMark, runText, runSource,
  source, sourceWord, sourceWordEnd, target, isOverText)`, or null when the point is neither in an element's box nor on one of its
  glyphs or raised marks. `offset` is a UTF-16 offset into
  `DafElement.text`. `source` is the run's `DafTextSource` (from `srcs`), `sourceWord` the word at the point in
  that source (`DafRunSource.firstWord` plus the words of the run before it) and `sourceWordEnd` the word after
  it; on a run that differs from its source the two are the run's whole source range, and they are equal on an
  insertion. `target` is the `DafTextSource` the run refers to, or null (open it on a tap). `isMark` and `runText` tell a
  reference mark and its letter (make it tappable), and `isOverText` is true only on a character's box, not on
  the empty room of a short or centered line's box (show a text cursor only then). A raised mark under the
  point wins, then an element with a glyph under the point, over one whose box merely contains it; a glyph
  that overflows its element's box (a wider host font) still answers. Off the text, the element whose box's
  vertical center is nearest answers; lines that the data draws over each other stay ambiguous.
- `boxesForRange(element, start, end)`: rectangles covering a character range of one element.
- `elementRect(element)`, `drawnElements`, `toPage(local, widgetSize)`, `fromPage(...)`,
  `RenderDafPage.toPage(local)`.

**Text, search and sources** (`DafTextIndex`, built from a `DafPage`; no layout needed)
- Text coordinates everywhere are an element index and UTF-16 offsets into its `DafElement.text`
  (`DafTextRange(element, start, end)`, `DafTextPosition`), the same as `DafHit.offset` and `boxesForRange`.
- `find(query, {normalize, stream})`: every occurrence, as `DafTextMatch(stream, ranges)`. A stream's lines
  are searched as one text joined by spaces, so a match wraps from line to line (one range per line); runs of
  white space count as one space and reference marks are skipped (a match around a mark gets a range
  on each side of it, so a decoration does not paint the mark). `normalize` is called per grapheme cluster
  (and on the query) to ignore nikud, ta'amim or punctuation the way the host's search does: return the bare
  letter, or '' to drop the cluster.
- `rangesForSource({ref, lineIndex, title, sourceIndex, wordStart, wordEnd})`: where a source anchor (a line
  of the source book, optionally words [wordStart, wordEnd)) is on the page. `sourcesForRange(range)`: the
  other way, `DafSourceRange(source, sourceIndex, wordStart, wordEnd)` per source. Words are counted per run
  from `DafRunSource.firstWord` (the word its first letter belongs to), one more per later word of the run.
  A run that differs from its source (`DafRunSource.differs`) has no word-to-word correspondence, so it counts as
  a whole:
  - `sourcesForRange`: a range that touches any of it covers its whole source range. On an insertion
    (`sourceWords` 0) the result is an empty `DafSourceRange` at its place (`wordStart == wordEnd`), so the source
    line is still known.
  - `rangesForSource`: when any of its source words is asked for, the whole run is in the result. An insertion is
    in it only when the asked words include both its neighbours (the word before it and the word after it), or
    when no word range is given. So to highlight a whole source line with the insertions at its ends, leave out
    `wordStart` and `wordEnd`.
  - `DafSourceSpan.wholeWords` (in `DafTextFragment.sources`): the number of source words such a run stands for; null
    for a run that matches its source word by word.

  An empty range is a caret on the character at its offset (at the end of a line, on its last character, as
  the hit test answers there).
- `targetsForRange(range)`: the texts that the runs in the range refer to (`DafRun.target`), each once, in order;
  it sees reference marks and runs without a source.
- `rangesBetween(start, end)`: the ranges between two positions of a stream, in stream order.

**Selection** (`DafSelectionController`)
- `begin`, `extend`, `extendGlyph`, `clear`; `anchor`/`extent` as set, `start`/`end` (and `ordered`) in
  reading order; `ranges(page)`, `selectedText()`, `selectedSources()`, `indexOf(page)`.
- `selectedText()` leaves out reference marks (`mk` runs) unless `includeMarks: true`; a selection of marks
  only keeps them. `register(page, data)` with the same `DafPage` again does nothing, so a host may call it
  in `build`.
- `selectedTextNow()` / `selectedSourcesNow()`: the same answers synchronously, from the registered pages
  only (null when a page of the selection is not registered); the async ones load the missing pages and
  compute them the same way, a page selection included.
- Clicks: `selectWordAt` (double click), `selectLineAt` and `selectParagraphAt` (triple click; a paragraph is
  the stream's text from the same source segment as the clicked run, else the line).
- `selectAll(page, {stream})` selects a stream on a page; `selectPage(page)` every stream of it
  (`selectedPage`; its text gives one stream per line). A page selection has no single end: `extend`,
  `extendGlyph` and `moveFocus` with `extend` leave it as it is, and `DafSelectablePage` shows no handles for it;
  `moveFocus` without `extend` (an arrow without Shift) collapses it to the end (forward) or the start of the
  page's first stream.
- Keys: `moveFocus(DafTextGranularity.character | word | line | lineBoundary | stream, forward:, extend:)`
  moves the extent in reading order (forward = toward the end of the text, which is to the left: map
  ArrowLeft to `forward: true`); without `extend` the selection collapses there. Lines are the stream's next
  or previous line in reading order (logical, not visual). A move crosses to a neighbouring page only when it
  is registered.

**Decorations** (`DafDecoration`, `DafDecorationStyle`)
- `DafDecoration(range:, color:, style: fill | underline | outline, aboveText: false)`: a host mark on a
  `DafTextRange` (search hits, commentary anchors, notes), independent of the selection.
- `DafPageView(decorations:)`, `DafSelectablePage(decorations:)` and `paintPage(..., decorations:)` paint them
  under the text (between paper and ink) or over it. An equal list does not repaint; a changed one repaints
  the page view, which replays the recorded drawing. Without decorations nothing more is drawn (the page
  paints exactly as before). `DafPreparedPage.decorationRects(decoration)` gives the rectangles in page
  coordinates (computed once per decoration), e.g. to draw the same marks into a PDF.

**Accessibility**: `DafSelectablePage(semanticsLabel:, anchorHandleLabel:, extentHandleLabel:)`: the page's label
for screen readers (e.g. "ברכות ב ע"א") and the selection handles' labels (default "תחילת הבחירה" and
"סוף הבחירה"). `DafSelectablePage(color:)` sets the handles' color (the selection is painted in it at 28%
opacity, times the color's own alpha); by default it is the ambient `DefaultSelectionStyle.cursorColor`, which
a `MaterialApp` sets to the theme's text cursor color (its primary color unless
`textSelectionTheme.cursorColor` is set). A nested `Theme` or `TextSelectionTheme` passes on its cursor color
only when it sets one: a nested `Theme` that changes only `colorScheme.primary` does not recolor the handles.

**Versions**: `kDafRendererVersion` (the package version, '0.13.2'), `kDafMaxPageFormatVersion` (the highest page
`v` it reads, 2) and `dafRendererSupports(minimum)`: an edition whose recipe needs a newer renderer
(`dafRendererSupports(edition.minRenderer) == false`) can be refused before its pages are drawn differently.

## Exporting the layout

`DafPreparedPage.exportLayout()` returns everything the page paints, read-only, so a host can draw the page
again elsewhere, for example into a vector PDF with its own OpenType shaper and embedded fonts. It is
computed on the first call (never while painting) and kept until `releaseLayoutExport()` or `dispose()`;
while kept it counts in `estimatedBytes` (`kDafBytesPerExportBox` per box, about 1.5 MB for a typical page).
A host that needs only word boxes passes `clusters: false`, which is much faster and smaller: the runs that
have words then come without `clusters`.

All coordinates are page coordinates (logical px at `layoutWidth`, x from the left, y from the top):
`DafLayoutExport.size` is the page size, and `paintTransform(dst)` is the transform `paintPage` applies to
draw it into `dst` (a translation and a uniform scale of `dst.width / layoutWidth`). Draw, in order:

1. `frames`: the ornamental frame of a tractate-opening header. Each `DafFrameTile` draws the region `source`
   of the 90-unit art (`DafExportFrame.art`: `DafFrameRect`, `DafFrameCircle`, `DafFramePath` of quadratic
   Béziers, stroked with `strokeWidth` or filled) scaled into `destination` and clipped to it. The scale can
   differ in x and y and applies to the strokes.
2. `diagrams`: `DafExportDiagram.mask` (1 bit per pixel, MSB first, rows byte-aligned, 1 = ink, which a PDF
   image mask takes as it is; `alphaMask()` gives 8-bit alpha) scaled into `rect`, in ink; `altText` is the
   alternative text for the PDF's tags.
3. `rules`: the separator lines (elements with the class `rule`), each a rectangle to fill in ink.
4. `lines`: one `DafExportLine` per drawn element, or one per row of a heading with `rows` (the same `element`,
   numbered by `row`, each with its part of the runs). A line is one paragraph drawn at `origin` relative to
   `(anchorRight, 0)` and scaled horizontally by `scaleX` around `anchorRight` (`toPage` maps a point of the
   paragraph). Its `runs` (one per `DafElement.runs` entry) give the text drawn, the font role, the resolved
   `fontFamily` (and `fontFamilyFallback`), `fontWeight`/`bold`, the `fontSize` drawn (after the run's own size,
   `rashiEm` and the font's size adjustment; `emSize` before the adjustment), the `letterSpacing` after tracked
   letters (never after a letter with marks: `spacing` below tells it per letter) and the `wordSpacing` after
   spaces (px before `scaleX`; when the line's `gaps` is not empty, only after the spaces at those offsets), the
   `fontFeatures` to shape it with (from the page's `faces`), `isMark` and the run's `baseline` (a mark's is
   raised, and so is a run's whose style has a `rise`). A run whose style has an `sx` gives it as its own
   `scaleX`: its glyphs are scaled by it and by the line's. Its `spacing` values already include it.

Each run has `clusters` (one box per grapheme cluster, a letter with its marks) and `words` (one per word), as
laid out by the paragraph that paints them: `rect` in page coordinates after `scaleX` (horizontally the
advance with its spacing, vertically the font's ascent to descent for that text, not the line box, which is
`DafExportLine.bounds`), `start`/`end` in `DafElement.text`, and `spacing`, the letter or word spacing inside
the box (px before `scaleX`). To place text exactly, draw each cluster (or each word, keeping the shaper's
kerning inside it) right to left at its box, at the run's baseline and size, scaled by the line's `scaleX`: in
right-to-left text the engine puts a letter's spacing at its right, so the glyph starts at `rect.left` and
spans `rect.width - spacing * scaleX` (checked by rendering OT Vilna at `track` 0.08: the ink of each tracked
letter starts at its box's left edge, and the gap before the next letter is inside that letter's box).
A mark's run also gives its `rise` above the line's baseline (`baseline + rise` is the line's), so a PDF can
keep it on its line with a text rise (`Ts`). The engine picks a fallback family per character, and a host
cannot learn from the package whether, or for which characters, it drew a fallback or system face:
`ui.Paragraph` does not expose the face of a glyph. A host whose fonts lack a character resolves it its own
way. Word boxes agree with `boxesForRange`, and a run's cluster widths add up to its width.

The page border of `DafPageView` (`DafStyle.showPageBorder`) is display chrome outside `paintPage` and is not
exported.

## Performance and memory

Measured with the example's harness (`--bench`, below) on Windows (Intel UHD 770, window 1264×681,
profile build), the real database, 125 flips with prefetch (radius 1), a 4 s zoom 1→8→1 and 2 s pans
at 4× and 8×. Medians of 2 runs, in ms (raster = GPU thread, build = UI thread of the frame). This
machine has environmental raster stalls and its load changed during the day, so only runs from the
same hour are compared.

Same hour, the previous package (before) against this one (`DafViewport`, default settings):

| | Skia before | Skia now | Impeller before | Impeller now |
|---|---|---|---|---|
| flip frame build, median / p90 | 2.2 / 3.4 | 0.6 / 0.8 | 8.5 / 22.6 | 0.6 / 0.7 |
| flip frame raster, median / p90 | 10.2 / 17.7 | 11.7 / 17.0 | 30.0 / 410 | 16.2 / 19.9 |
| flip frame, vsync to raster end, median | 23.3 | 13.3 | 100.6 | 18.1 |
| zoom 1→8→1 raster, avg / p90 | 18.3 / 23.4 | 13.8 / 16.4 | 26.0 / 44.2 | 11.1 / 17.2 |
| zoom frames over 16 ms (of ~240) | 132 | 62 | 215 | 73 |
| pan at 8×, raster avg / p90 | 7.8 / 9.6 | 5.2 / 4.9 | 7.9 / 8.5 | 5.3 / 6.0 |
| peak RSS (MB) | 929 | 593 (337 with the raster-cache fix below) | 296 | 285 |

The flip gain is the scheduling: the old cache ran a whole page's layout (~50 ms) as one idle task,
which ran before the pending flip frame; now the work is sliced and the frame goes first. Under
Impeller, recording the text in the frame was the other half (now recorded in the background).

A calmer hour, final code: flip build 1.1 / 1.7 (Skia, no recording) and 0.4 / 0.5 (Impeller), flip raster
6.6 / 9.9 and 9.8 / 12.1, zoom raster 3.2 / 6.8 and 3.1 / 8.4, pan raster under 1.6.

**Culling** (pan at 8×: 10 lines drawn instead of 154): raster time does not change measurably (the
engine already culls the picture's operations), but under Skia the peak memory while zoomed drops from
~930 MB to ~600 MB.

**Skia raster cache** (`RenderDafPage.rasterCacheMaxScale`, default 0): the remaining Skia peak was
Skia's raster cache keeping bitmaps of the page's layer: a whole page rasterized at 4× or 8× once the
transform stood still, and recently shown pages at fit-to-width while flipping. The page view now marks
its layer as changing (`setWillChangeHint`), so no bitmap is kept. Same hour, Skia, with `DafViewport`,
2 runs each (before = old behaviour, `rasterCacheMaxScale: double.infinity`):

| Skia | before | now |
|---|---|---|
| RSS peak: flips / zoom 1→8→1 / pan 4× / pan 8× (MB) | 288 / 351 / 446 / 685 | 210 / 332 / 335 / 327 |
| max RSS / after zoom / idle (MB) | 686 / 490 / 275 | 337 / 329 / 309 |
| flip raster, median / p90 | 6.3 / 9.7 | 6.1 / 9.1 |
| zoom raster, avg / p90; frames over 16 ms | 3.2 / 6.5; 4 | 3.4 / 7.1; 4 |
| pan 4× / 8× raster avg | 0.5 / 0.7 | 0.4 / 0.4 |
| static frames between flips, raster median / p90 | 1.3 / 3.7 | 1.1 / 1.5 |

Impeller has no raster cache; its numbers did not move (max RSS 277 → 274 MB, zoom 3.1 / 8.5 both).
Set `rasterCacheMaxScale` to e.g. 1.5 to let Skia cache the page at fit-to-width only (peak 360 MB).

**Pinch under Impeller**: with the drawing recorded ahead, a continuous zoom under Impeller is not worse
than under Skia (avg / p90 10.9 / 18.7 against 15.3 / 20.2 in the same hour; 3.0 / 7.9 against 4.3 / 8.0
in the calm hour). `DafScaleSnapshot.always` makes it nearly free (Impeller 6.6 / 5.1 busy, 1.0 / 0.6
calm) but raises the peak RSS under Impeller from ~280 MB to 800–950 MB (snapshot textures are freed
late), and the text is soft during the gesture. Hence opt-in.

**Memory per page**: a prepared page retains ~6.2 MB (28 KB per drawn line; 40 pages, 9,085 lines,
both renderers), so radius 1 (3 pages) holds ~19 MB and radius 2 (5 pages) ~31 MB; measured flip peaks
with radius 2 were 13–19 MB higher than with radius 1. Disposal works: over 330 flips the RSS stays flat
(Skia 267–333 MB, Impeller 245–273 MB, sampled every 25 flips), and returns to ~260 MB idle. Recording
the drawing under Skia would add ~70 MB of peak (text blob caches), so the cache records under Impeller
only. Pick `radius` / `maxPages` with `estimatedBytes`.

### Harness

```
cd example
flutter build windows --profile
build/windows/x64/runner/Profile/tzurat_hadaf_example.exe --bench=out.json <db> --fonts=<dir> [options]
```

Options: `--flips=N` (125), `--radius=N` (1), `--maxPages=N`, `--zoom=0|1`, `--pump=0|1` (keep frames
flowing while the next page is prepared), `--cull=0|1` (use a `DafViewport`), `--snap=never|always|auto`,
`--recordDrawing=0|1`, `--record=0` (never replay recordings), `--snapPixels=N`, `--oversample=X`,
`--mem=N` (retained memory of N prepared pages), `--rcScale=X` (`rasterCacheMaxScale`), `--skiaCacheMb=N`
(Skia GPU resource cache limit). Set `DAF_RENDERER=skia` in the environment to disable
Impeller (`windows/runner/main.cpp`), as Otzaria ships on Windows. The JSON has, per phase, frame
build/raster/vsync statistics, flip-frame statistics matched by frame number, and RSS.

## Platforms

- Windows, Linux, macOS, Android, iOS: everything. The example builds as an Android APK
  (`flutter build apk --profile`; `kotlin.incremental=false` in `android/gradle.properties` when the
  pub cache and the project sit on different drives). The package adds `libsqlite3.so` (1.7 MB)
  and `libzstandard_android.so` (0.4–0.6 MB) per ABI and ~0.4 MB of Dart code: +8.0 MB for the fat
  profile APK (3 ABIs) against an empty Flutter app, ~2.6 MB per ABI.
- Web: the package compiles (the example's `lib/web_smoke.dart` builds with `flutter build web`, also as
  Wasm), but the database layer is SQLite through FFI: on the web `DafDatabase.open` throws
  `UnsupportedError` and `decodePageBlob` needs a `decompressor`. Load pages another way and give
  `DafPageCache` a loader.

## Example

`example/` opens a database given on the command line (or `TZURAT_DB`), or the test fixtures when
there is none, and shows a page fit to width in an `InteractiveViewer`. Arrow keys and the app-bar
buttons flip pages, a tap shows the hit-test result and underlines the tapped word (a decoration),
and the moon button switches to dark colors. Fonts are loaded at run time from `--fonts=<folder>`
(or `TZURAT_FONTS`).

```
cd example
flutter run -d windows -a "path/to/tzurat_hadaf.db" -a "--fonts=path/to/fonts"
```

## Tests

`flutter test` runs the parser, database (round trip through a database built from the fixtures),
layout, widget, cache and hit-test tests. The layout tests need the fonts: set `TZURAT_FONTS` to the
folder with the files named above. The database tests use the real zstd library when they find
`zstandard_windows.dll` (`TZURAT_ZSTD_DLL`, or the example's Windows build), and otherwise valid
zstd frames made of raw blocks.

`TZURAT_FID_OUT=<folder> flutter test test/fidelity_test.dart` renders every fixture to PNG at
width 1000 for visual comparison.
