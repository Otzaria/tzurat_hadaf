## Unreleased

- `DafBookTurnController.turn(interrupt: true)`: a request made while the page is moving lands it at once and gets a
  full turn of its own. The default is unchanged: the request is applied after the page lands, without an animation.
- `DafBookTurnController.finish()` lands the page at once, `isAnimating` says that it is visibly moving, and
  `turn(duration: ...)` sets the length of one turn. `DafBookTurn.curve` sets the easing (default `easeOutCubic`).
- A request made while a turn is still being prepared makes one turn, to the latest target. The turn used to run to
  its old target first. A failed target that was already replaced no longer drops the one that replaced it. When
  requests keep coming faster than a turn can be prepared, the spreads that were reached are shown without a turn.
- The letters no longer break up while the page moves: its strips are drawn with filtering.
- A moving page lands when the reader is resized or `enabled` is turned off, in place of stretching the old snapshots.
  A turn that is still being prepared then changes the spread without an animation.

## 0.13.1

- `DafContinuousView`: when the page size changes, for example while a side pane opens, the reading position is kept in
  the first frame too. Each step of the change drew one frame at another place in the book.
- `exportLayout(clusters: false)` leaves out the cluster boxes of the runs that have words, for a host that only
  needs word boxes. It is several times faster. The default is unchanged.
- Plain justified lines build their spacing spans directly, preserving the placement of every space.

## 0.13.0

New optional keys of the page format, all described in DAF-FORMAT. Page payload versions and storage formats are
unchanged, and pages without these keys draw pixel for pixel as in 0.12.1. A page that uses any of them requires
renderer 0.13.0: older readers ignore the new keys, so a host must check the version.

- `runStyles` (page): named looks of runs. A run that carries the name among its flags takes the style's `font`,
  `size`, `rise`, horizontal scale (`sx`), letter spacing (`track`) and the room after it (`gap`), also on reference
  marks. `DafPage.runStyles`, `DafRunStyle`; `DafStyle.missingFaces` includes the fonts they name, and
  `DafStyle.faceFor(page, name)` gives the face of such a name, or null. As everywhere, a letter with vowel points or
  cantillation marks is never letterspaced.
- `spaces` (element): the width of each space of a `natural` line or heading. `DafElement.spaces`.
- `sx` (element): the horizontal scale of a `natural` line or heading. `DafElement.scaleX`.
- `DafExportRun.scaleX`: a run's own horizontal scale, on top of its line's. A host that draws the export must apply
  it; it is 1 on every page without run styles. A run's `rise` can now be other than 0 without `isMark`.
- On a page with run styles, an underline (`DafDecorationStyle.underline`) is one straight bar for all of the range on
  its line, under the lowest baseline in it.
- On a page with run styles, the letters of every run are painted on its baseline, and its boxes stand there, at every
  `layoutWidth`. The engine rounds both to whole px of the layout, each up to half a px away, and the runs of a line
  came apart when the page was drawn larger than it was laid out. Other pages keep the rounding and draw as before.
- `DafPage` and `DafElement`, and so their `copyWith`, throw a `DafFormatException` for a run style, `scaleX` or
  `spaces` that the JSON reader refuses for its values, and for `spaces` in a justified element.
- Justified and letterspaced lines are built faster: the full text style is set once for a stretch of text, and only the
  letter spacing changes inside it. The drawing is the same.

## 0.12.1

The first published 0.12 release (0.12.0 was tagged, but its CI run failed before publishing).

Performance, accessibility and copying, and the Mikraot Gedolot marker tokens in DAF-FORMAT. The layout is
unchanged: pages draw pixel for pixel as in 0.11.0.

- DAF-FORMAT names the marker tokens of the Mikraot Gedolot pages, so a strict importer accepts them: the class
  `short-translation` and the run flags `chapter` and `commentary-verse`. They describe what the layout decided and
  are drawn exactly as without them, as every earlier renderer already does, so a page that has them needs no newer
  renderer. The format document's title now says it covers page versions 1 and 2.
- **Behavior:** `selectedText()` and `selectedTextNow()` leave out reference marks (`mk` runs) glued to the words;
  `includeMarks: true` gives the old text. A selection of marks only keeps them. `DafTextFragment.marks`,
  `textWithoutMarks`.
- **Behavior:** `DafPageCache.focusRange` no longer throws when the visible range exceeds the budget: it keeps the
  budget's pages around the current one.
- **Behavior:** `DafPageView(semanticsIncludeText: true)` exposes one child node per selection stream and per
  diagram, with its rectangle, in the page data's order, instead of the whole page text as the node's value
  (`DafPreparedPage.semanticsBlocks`; `semanticsText` stays).
- The current page is prepared in slices of `urgentSliceMicros` (default 8 ms) instead of in one go, so a flip no
  longer blocks a frame for the whole layout; the neighbours wait until it is ready.
- A line drawn without word spacing or tracking reuses the paragraph the engine measured it with instead of shaping
  the text again (`DafPreparedPage.prepare` and the cache; `DafLayout.decide` keeps none).
- A style change of colors or `showPageBorder` only keeps each cached page's layout and rebuilds its paragraphs.
- `DafSelectionController.register` with the same `DafPage` again does nothing; `DafElement.text` is computed once.
- `DafSelectablePage` rebuilds only its selection layer and handles on a selection change, measures each range's
  boxes once per prepared page and repaints only when they change.
- `DafPage.fromJsonBytes` decodes UTF-8 and JSON in one fused decoder.
- CI runs the text-measuring tests with public copies of the fonts, and also on Flutter 3.50.1; a coarse time
  budget test for deciding and building the fixture pages.

## 0.11.0

New optional keys of the page format, all described in DAF-FORMAT. Page payload versions and storage formats are
unchanged, and pages without these keys lay out exactly as in 0.10.0. A page that uses any of them requires
renderer 0.11.0: older readers ignore the new keys, so a host must check the version.

- **Breaking:** `DafRun.toJson()` returns `List<Object?>` instead of `List<Object>`, since an anchor can be `null`.
- Anchors of four numbers, `[srcIndex, firstWord, nSource, nText]`, for print that differs from its source: an
  abbreviation, a replaced word, or an insertion (`nSource` 0). `DafRunSource.sourceWords`, `textWords` and
  `differs`. Such a run stands for its source range as a whole: `sourcesForRange`, `selectedSources` and the hit
  test give the whole range (empty, at its place, for an insertion), and `rangesForSource` gives the whole run; an
  insertion only when the asked words include both its neighbours or no word range is given.
  `DafSourceSpan.wholeWords` is the number of words in that range.
- An explicit `null` anchor (reviewed, no official source) is kept: `DafRun.unsourced`. The constructor
  `DafRun.anchored` takes every optional field of a run.
- Run targets: a fourth item in a run points to the `srcs` entry of the text it refers to (`DafRun.target`,
  `DafHit.target`), such as a printed reference or the note of a reference mark. `DafTextIndex.targetsForRange`
  lists the texts a range refers to. Two adjacent marks of which either one has a target are drawn without the gap
  between them. `DafHit.sourceWordEnd` is the end of the source words at the point.
- Run flags `square` and `title` (that font at regular weight, without a change of size) and `hang` (a mark that
  takes no width, in a page header or an enlarged word; it stands above the word, higher than a usual mark, except
  in an enlarged word without `"jc":"flex-start"`).
- Element keys `natural` (letters at their natural width: no squeeze, stretch, tracking or smaller font; with
  `"ta":"justify"` the word spaces fill the line, or each row of a heading), `gaps` (the only spaces that widen
  then), `rows` and `pitch` (a heading of several rows that stays one text; the default distance between them is
  `kDafTitlePitch`). `DafLayout.overflowLines` lists the natural lines and headings wider than their place.
- The class `rule` (`DafElement.isRule`): a separator line in the ink color.
- Page key `faces` (`DafPage.faces`, `DafPageFace`): names for a font at a given size and with given OpenType
  features, which `fonts` can use, so one font file serves at several sizes. A host gives features to its own fonts
  with `DafFace.features`, or `squareFeatures`, `rashiFeatures` and `titleFeatures` of `DafFonts`.
- Page key `styles`: element keys shared by several elements through `s`. They are resolved when the page is
  read, and `toJson()` writes them on the elements.
- Layout export: `DafLayoutExport.rules`, `DafExportRun.fontFeatures`, `DafExportLine.gaps` and
  `DafExportLine.row`. A heading with `rows` is exported as several `DafExportLine`s with the same `element`, one
  per row.
- `DafPage.toJson` keeps the word counts of an anchor, which were dropped before.
- DAF-FORMAT documents the keys `si` and `so`, the `title` and `lineIndex` of a `srcs` entry, and the renderer
  version each key needs.

## 0.10.0

- Tracking: a word joiner (U+2060) does not end the word, so the letter after it is still spaced; other
  format characters still end it.
- A space before a word of word joiners only (text a host hid in place, keeping the word count) is drawn
  as a joiner: no width and no justification, so the line has no double gap. Offsets do not move.
- `isSpaceUnit` and `wordRanges` are public: the reference implementation of the word rule in DAF-FORMAT
  "Counting source words" (white space is the JavaScript `\s` set, which unlike Dart's `\s` includes U+0085).
- `DafPage.copyWith`, `DafElement.copyWith` and `DafRun.copyWith` cover every field, so a host that transforms
  the text (hiding nikud, substituting a name) replaces only what it changes and keeps fields added later; and
  `toJson()` on the page, element, run, diagram and text source writes the JSON `DafPage.fromJson` reads back.
  `DafPage.sources` is now the refs of `sourceDetails` (a page built with `sources` alone gets one entry per
  ref), so the two cannot disagree.
  A test round-trips the fixtures and a page using every key through both.
- Layout export for redrawing a page elsewhere, such as a vector PDF with the host's own shaper and fonts:
  `DafPreparedPage.exportLayout()` (`DafLayoutExport`) gives, per drawn element, its box, baseline, scaleX and
  paragraph origin, and per run the text drawn, role, resolved font family and fallbacks, weight, font size,
  letter and word spacing, mark flag, color, baseline, and the box of every grapheme cluster and word as the
  painting paragraph lays them out; also the header frames (tiles of the frame art as rectangles, circles and
  quadratic paths) and the diagrams (rectangle, 1-bit mask, `alphaMask()`, alternative text). Computed on the
  first call and kept until `releaseLayoutExport()` or `dispose`; while kept it counts in `estimatedBytes`
  (`kDafBytesPerExportBox`). A raised mark's run gives its `rise` above the line's baseline (for a PDF text
  rise). The face the engine falls back to for a character is not exposed (`ui.Paragraph` does not report it).
  `paintTransform(dst)` is the transform `paintPage` applies.
- Decorations: `DafDecoration` (a `DafTextRange`, a color, `DafDecorationStyle.fill`, `underline` or
  `outline`, under or over the text) on `DafPageView.decorations`, `DafSelectablePage.decorations` and
  `paintPage(decorations:)`, independent of the selection; `DafPreparedPage.decorationRects`. An equal list does
  not repaint. Without decorations a page paints exactly as in 0.9.0.
- `DafTextIndex.find(query, {normalize, stream})`: matches in a page's streams, wrapping from line to line,
  skipping reference marks (a match around a mark has a range on each side of it), with a per-cluster normalizer to ignore nikud, ta'amim or punctuation
  (`DafTextMatch`). `rangesForSource` maps a source line and word range to page ranges, `sourcesForRange` maps
  a page range back to source words (`DafSourceRange`), and `rangesBetween` splits two positions into ranges.
  `DafSourceSpan.sourceIndex`.
- Selection: `selectWordAt`, `selectLineAt`, `selectParagraphAt` (the run's source segment), `selectAll` (a
  stream of a page), `selectPage` (every stream), `moveFocus` by `DafTextGranularity.character`, `word`,
  `line`, `lineBoundary` or `stream` in reading order, with or without extending, `start`/`end`,
  `selectedPage` and `indexOf`. A page selection shows no handles and is not extended; an arrow without
  Shift collapses it to the end (forward) or the start of the page's first stream.
- `DafSelectionController.selectedTextNow()` and `selectedSourcesNow()`: the selection's text and sources
  synchronously from the registered pages (null when one is not registered), a page selection included;
  `selectedText()` and `selectedSources()` compute them the same way after loading, for the selection at
  the call. A selection that ends at the start of a line no longer counts that line's source.
- `DafHit` tells the run's text and source (`runText`, `runSource`, `source`), the source word at the point
  (`sourceWord`) and whether the point is on a glyph (`isOverText`). An element with a glyph under the point
  now wins over one whose box merely contains it, and a glyph overflowing its element's box answers.
- `DafSelectablePage.semanticsLabel`, `anchorHandleLabel` and `extentHandleLabel` (the Hebrew labels stay the
  defaults), and `color` for the handles and the selection. Without it the color is the ambient
  `DefaultSelectionStyle.cursorColor`, and the widget no longer imports the Material library. Under a
  `MaterialApp` that is the app theme's cursor color, by default its primary color as before. A nested `Theme`
  or `TextSelectionTheme` that sets a cursor color applies too; a nested `Theme` that only changes
  `colorScheme.primary` no longer recolors the handles (pass `color:`). The selection's opacity multiplies the
  color's own alpha.
- `kDafRendererVersion`, `kDafMaxPageFormatVersion` and `dafRendererSupports(minimum)`, so a host can refuse an
  edition that needs a newer renderer.
- The header frame is painted from the same shapes the export gives (pixel for pixel as before). Page payload
  versions and storage formats are unchanged.

## 0.9.0

- Add optional element `track`: a local justified-line tracking budget, clamped to 0–0.5 em.
  Zero disables tracking locally; absent or null inherits the unchanged page budget (capped at 0.08 em).
  Nonnumeric or nonfinite values are invalid. Nonjustified lines and headings retain their existing behavior.
  Page payload versions and storage formats are unchanged; a non-null local key requires renderer 0.9.0.

## 0.8.0

* Add bounded, source-backed monochrome diagram elements in page format v2.
* Preserve v1 rendering and text selection; expose diagram alternative text to screen readers.

## 0.7.0

- New optional page key `track` (`DafPage.track`, default 0: off): a justified line narrower than its target first
  adds letter spacing between the letters of each word, up to that many em of each run's size (before
  `size-adjust`), then stretches its letters (`stretch`), and only the rest goes to the word spaces. The value is
  clamped to 0–`kDafMaxTrack` (0.08); a value that is not finite makes the page invalid. Only Hebrew letters
  without marks that follow a letter of the same word are spaced: Flutter spreads letterSpacing over the glyphs of
  a cluster, so a letter with nikud or ta'amim is left as it is, and its marks stay on it. The line is measured and
  drawn with the same spacing. Pages without the key, or with `track` 0, lay out exactly as in 0.6.0.
- `DafLayout.stats` has a `tracked` counter.
- Geresh and gershayim, and an ASCII `"` or `'` between two Hebrew letters, count as letters of the word for
  tracking, and the maqaf ends the word. The presentation forms are letters of the word, but only the wide letters
  U+FB20–FB28 are spaced (the others carry marks).
- New optional element key `fonts` (`DafElement.fonts`), of the same shape as the page's: the fonts of that
  element's runs by role, for example `{"rashi": "Mekorot-Medium"}` on a line set smaller. A role it names
  replaces the page's for that element only (`DafStyle.fontsFor(page, element)`); a role it leaves out, or names
  with a face the host lacks, keeps the page's font and then `DafStyle.fonts`. The element is measured and drawn
  with the same face. `DafStyle.missingFaces` reports its missing names too. Pages without the key lay out
  exactly as in 0.6.0.

## 0.6.0

- New optional page key `rashiEm` (`DafPage.rashiEm`, default 1): the font-size multiplier of `rashi` runs inside a
  square-script (`g`) line, such as the Rema's gloss in a Shulchan Arukh line, which the print sets smaller than
  the line. Runs that also carry `small`, `mk` or `cap` keep their own size. The value is clamped to
  `kDafMinRashiEm` (0.5)–1; a value that is not finite makes the page invalid. The line is measured and drawn
  with the same sizes. Pages without the key, or with `rashiEm` 1, lay out exactly as in 0.5.0.

## 0.5.0

- New optional page key `fonts` (`DafPage.fonts`): the font a page was laid out with for a role (`square`,
  `rashi`, `title`), by name. The host lists the fonts it has under those names in `DafStyle.faces` (`DafFace`:
  family, baseline, size adjustment; `DafFace.fromMetrics` reads the baseline from the font file). A page is
  drawn with the named faces the host has (`DafStyle.fontsFor`); a role it does not name, or names with a font
  the host lacks, keeps `DafStyle.fonts`. `DafStyle.missingFaces` lists the names a host lacks.
- `DafFonts.withFace` puts a face in one role.
- Pages without `fonts` lay out exactly as in 0.4.0: they get `DafStyle.fonts` itself.

## 0.4.0

- New optional page key `stretch` (`DafPage.stretch`, default 1: off). On a page that sets it, a justified line
  narrower than its target first stretches its letters by up to that factor of its usual width (the per-kind
  `df` squeeze, else 1), and only the rest goes to the word spaces, so lines with few words have smaller gaps.
  The value is capped at `kDafMaxLetterStretch` (1.05), and a line's scaleX never exceeds max(`df` squeeze,
  `stretch`). Pages without the key lay out exactly as in 0.3.0. Lines that are not justified (ragged, single,
  centered, drop words, explicit left/right/center, loose margin lines, headings) and justified lines without
  spaces never stretch.
- `DafLayout.squeezedLines` (`DafSqueezedLine`) lists the lines whose letters are squeezed below
  `kDafSqueezeFloor` (0.92) of their usual width, so a content generator can find bad line breaks. The floor
  is a report, not a limit: such lines are still squeezed to fit their target, as before.
- `DafLayout.stats` has `stretched` and `belowFloor` counters.

## 0.3.0

- New run flag `rashi`: the run is drawn in Rashi script inside a square-script line, as the Rema's gloss in a
  Shulchan Arukh line. Older readers keep the line's script for it.
- Raised reference marks are now painted (they were laid out but invisible).

## 0.2.0

- Add text and source selection with draggable handles.
- Add continuous page scrolling and animated book turns with bounded repeated navigation.
- Preserve the visible page while page dimensions change.
- Add optional page borders and improve marginal text justification.
- Keep format validation and font parsing safeguards.

- A Rashi-script line (`r`, `t`, or `mg` without `sq`) that does not fit first narrows its word spaces, down to
  0.6 of the font's space, and only then squeezes its letters. Square-script lines keep squeezing only.
- A loose margin line stops justifying at a word gap of 1.25 em (was 1.0 em) and is right-aligned beyond it.
- `DafLayout.stats` has a `narrowed` counter (lines whose spaces were narrowed).

## 0.1.0

First release.

- Reader for the tzurat-hadaf page data format, version 1: SQLite file with zstd-compressed page JSON
  (`DafDatabase`, `DafPage`), with a decoder hook for platforms without FFI.
- Layout engine that redoes the font-dependent decisions (squeeze, justification, loose margin lines,
  heading fit) with the host's fonts (`DafLayout`, `DafPreparedPage`, `DafFontMetrics`).
- Page widget painting one paragraph per line in a single render object (`DafPageView`), with culling
  to the visible rect (`DafViewport`), scale snapshots, dark-mode recoloring, hit testing and semantics.
- Page cache with prefetch around the focused page, a memory budget and an event-loop task runner
  (`DafPageCache`).
