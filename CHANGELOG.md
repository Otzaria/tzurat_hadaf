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
