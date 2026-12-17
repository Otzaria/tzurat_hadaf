/// Displays fixed printed page layouts (tzurat hadaf: the Vilna Talmud, the Rambam, Mikraot Gedolot) from the
/// tzurat-hadaf page data formats v1 and v2.
library;

export 'src/book_turn.dart' show DafBookTurn, DafBookTurnController;
export 'src/continuous_view.dart' show DafContinuousController, DafContinuousView;
export 'src/decoration.dart' show DafDecoration, DafDecorationStyle;
export 'src/selection.dart';
export 'src/selectable_page.dart';

// the database layer uses SQLite through FFI; on the web DafDatabase.open throws
export 'src/database.dart'
    if (dart.library.js_interop) 'src/database_web.dart'
    show DafDatabase, DafDecompressor, DafPageRef, DafTract, decodePageBlob, kDafFormatName;
export 'src/engine.dart'
    show
        DafOverflowLine,
        DafSqueezedLine,
        clearMeasureCaches,
        kDafMaxElementTrack,
        kDafMaxLetterStretch,
        kDafMaxTrack,
        kDafMinRashiEm,
        kDafSqueezeFloor;
export 'src/layout_export.dart'
    show
        DafExportBox,
        DafExportDiagram,
        DafExportFrame,
        DafExportLine,
        DafExportRule,
        DafExportRun,
        DafFrameCircle,
        DafFramePath,
        DafFrameRect,
        DafFrameShape,
        DafFrameTile,
        DafLayoutExport;
export 'src/metrics.dart' show DafFontMetrics;
export 'src/model.dart'
    show
        DafDiagram,
        DafElement,
        DafFormatException,
        DafPage,
        DafPageFace,
        DafRun,
        DafRunSource,
        DafTextSource,
        DafVersionException,
        kDafFormatVersion,
        kDafDiagramFormatVersion,
        kDafTitlePitch;
export 'src/page_cache.dart' show DafPageCache, DafPageLoader, DafTaskRunner;
export 'src/page_view.dart' show DafPageView, DafScaleSnapshot, DafViewport, RenderDafPage;
export 'src/prepared_page.dart'
    show DafHit, DafLayout, DafPreparedPage, kDafBytesPerExportBox, kDafBytesPerParagraph, kDafLayoutWidth;
export 'src/style.dart' show DafFace, DafFontRole, DafFonts, DafStyle;
export 'src/text_words.dart' show isSpaceUnit, wordRanges;
export 'src/version.dart' show dafRendererSupports, kDafMaxPageFormatVersion, kDafRendererVersion;
