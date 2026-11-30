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
