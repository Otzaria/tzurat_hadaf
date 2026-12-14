// Performance harness: opens the real database, shows the first page, flips through
// pages with DafPageCache prefetch, zooms 1 -> 8 -> 1 and pans at fixed zoom levels in an
// InteractiveViewer, and writes frame timings and memory to a JSON file.
//
//   tzurat_hadaf_example.exe --bench=<out.json> [db] [--fonts=<dir>] [options]
//
// options (all optional):
//   --flips=N        pages to flip (default 125)
//   --radius=N       DafPageCache radius (default 1)
//   --pump=0|1       keep frames flowing while the next page is prepared (default 1; this
//                    machine has raster stalls after idle gaps even in a trivial app)
//   --zoom=0|1       run the zoom phases (default 1)
//   --mem=N          measure retained memory of N prepared pages (default 0 = skip)
//
// Run with DAF_RENDERER=skia in the environment to disable Impeller on Windows
// (windows/runner/main.cpp).
import 'dart:async';
import 'dart:convert';
import 'dart:developer' show Timeline;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

// The example is a Material app for Flutter >= 3.44, where material_ui is not yet the replacement.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

class BenchOptions {
  BenchOptions(this.out, Map<String, String> o)
    : flips = int.parse(o['flips'] ?? '125'),
      radius = int.parse(o['radius'] ?? '1'),
      pump = (o['pump'] ?? '1') == '1',
      zoom = (o['zoom'] ?? '1') == '1',
      mem = int.parse(o['mem'] ?? '0'),
      cull = (o['cull'] ?? '1') == '1',
      snap = DafScaleSnapshot.values.byName(o['snap'] ?? 'never'),
      maxPages = o['maxPages'] == null ? null : int.parse(o['maxPages']!),
      raw = o;

  final String out;
  final int flips, radius, mem;
  final bool pump, zoom, cull;
  final DafScaleSnapshot snap;
  final int? maxPages;
  final Map<String, String> raw;
}

double rssMb() => ProcessInfo.currentRss / 1048576;
double maxRssMb() => ProcessInfo.maxRss / 1048576;

/// Collects FrameTimings with their frame numbers.
class FrameLog {
  final frames = <FrameTiming>[];
  void start() {
    frames.clear();
    SchedulerBinding.instance.addTimingsCallback(_cb);
  }

  void _cb(List<FrameTiming> t) => frames.addAll(t);

  /// Waits for outstanding timings (they arrive in batches), then stops.
  Future<List<FrameTiming>> stop() async {
    await settle(3);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await settle(2);
    SchedulerBinding.instance.removeTimingsCallback(_cb);
    return List.of(frames);
  }
}

Map<String, Object> summarize(List<FrameTiming> f) {
  if (f.isEmpty) return {'frames': 0};
  List<double> ms(Duration Function(FrameTiming) g) => f.map((e) => g(e).inMicroseconds / 1000).toList()..sort();
  final b = ms((e) => e.buildDuration), r = ms((e) => e.rasterDuration), t = ms((e) => e.totalSpan);
  final v = ms((e) => e.vsyncOverhead);
  double p(List<double> v, double q) => v[math.min(v.length - 1, (q * v.length).floor())];
  double avg(List<double> v) => v.reduce((a, c) => a + c) / v.length;
  double r2(double x) => (x * 100).round() / 100;
  return {
    'frames': f.length,
    'buildMed': r2(p(b, .5)),
    'buildP90': r2(p(b, .9)),
    'buildMax': r2(b.last),
    'rasterAvg': r2(avg(r)),
    'rasterMed': r2(p(r, .5)),
    'rasterP90': r2(p(r, .9)),
    'rasterMax': r2(r.last),
    'vsyncMed': r2(p(v, .5)),
    'vsyncP90': r2(p(v, .9)),
    'totalMed': r2(p(t, .5)),
    'totalP90': r2(p(t, .9)),
    'over16ms': t.where((x) => x > 16.7).length,
    'rasterOver16ms': r.where((x) => x > 16.7).length,
    'over100ms': t.where((x) => x > 100).length,
  };
}

Future<void> nextFrame() async {
  final c = Completer<void>();
  SchedulerBinding.instance.addPostFrameCallback((_) => c.complete());
  SchedulerBinding.instance.scheduleFrame();
  await c.future;
  await SchedulerBinding.instance.endOfFrame;
}

Future<void> pumpFor(int ms) async {
  final sw = Stopwatch()..start();
  while (sw.elapsedMilliseconds < ms) {
    await nextFrame();
  }
}

Future<void> settle(int frames) async {
  for (var i = 0; i < frames; i++) {
    await nextFrame();
  }
}

int get frameNumber => ui.PlatformDispatcher.instance.frameData.frameNumber;

class BenchApp extends StatefulWidget {
  const BenchApp({super.key, required this.db, required this.refs, required this.opt});
  final DafDatabase db;
  final List<DafPageRef> refs;
  final BenchOptions opt;

  @override
  State<BenchApp> createState() => _BenchAppState();
}

class _BenchAppState extends State<BenchApp> {
  late final DafPageCache cache;
  final ctl = TransformationController();
  late final DafViewport? viewport = opt.cull ? DafViewport(controller: ctl) : null;
  RenderDafPage? get _ro => _pageKey.currentContext?.findRenderObject() as RenderDafPage?;
  final _pageKey = GlobalKey();
  final result = <String, Object?>{};
  var index = 0;
  Size view = Size.zero;

  BenchOptions get opt => widget.opt;

  @override
  void initState() {
    super.initState();
    result['options'] = opt.raw;
    result['renderer'] = ui.ImageFilter.isShaderFilterSupported ? 'impeller' : 'skia';
    result['rssStartMb'] = rssMb();
    SystemChannels.skia
        .invokeMethod<Object?>('Skia.getResourceCacheMaxBytes')
        .then((v) => result['skiaCacheMaxBytes'] = v, onError: (Object e) => result['skiaCacheMaxBytes'] = '$e');
    cache = DafPageCache.forDatabase(
      widget.db,
      widget.refs,
      radius: opt.radius,
      maxPages: opt.maxPages,
      recordDrawing: opt.raw['recordDrawing'] == null ? null : opt.raw['recordDrawing'] == '1',
    );
    if (opt.raw['record'] == '0') DafPreparedPage.replayRecordedDrawing = false;
    if (opt.raw['rcScale'] != null) RenderDafPage.rasterCacheMaxScale = double.parse(opt.raw['rcScale']!);
    if (opt.raw['skiaCacheMb'] != null) {
      SystemChannels.skia.invokeMethod<void>('Skia.setResourceCacheMaxBytes', int.parse(opt.raw['skiaCacheMb']!) << 20);
    }
    if (opt.raw['snapPixels'] != null) RenderDafPage.snapshotMaxPixels = int.parse(opt.raw['snapPixels']!);
    if (opt.raw['oversample'] != null) RenderDafPage.snapshotOversample = double.parse(opt.raw['oversample']!);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _run().catchError((Object e, StackTrace st) {
        result['error'] = '$e\n$st';
        _write();
        exit(1);
      }),
    );
  }

  void _write() => File(opt.out).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(result));

  /// Waits until page [i] is prepared, keeping frames flowing if [pump].
  Future<int> _waitReady(int i, {required bool pump}) async {
    final sw = Stopwatch()..start();
    while (cache.peek(i) == null) {
      if (cache.errors[i] != null) throw cache.errors[i]!;
      if (pump) {
        await nextFrame();
      } else {
        final c = Completer<void>();
        void l() {
          if (cache.peek(i) != null || cache.errors[i] != null) {
            if (!c.isCompleted) c.complete();
          }
        }

        cache.addListener(l);
        l();
        await c.future;
        cache.removeListener(l);
      }
    }
    return sw.elapsedMicroseconds;
  }

  Future<void> _run() async {
    view = context.size ?? const Size(1264, 681);
    result['view'] = [view.width, view.height];
    await settle(5);

    // 1. first page (fonts cold)
    final fl = FrameLog()..start();
    final sw = Stopwatch()..start();
    cache.focus(0);
    final p0 = await cache.get(0);
    setState(() => index = 0);
    await settle(2);
    result['firstPage'] = {
      'wallMs': sw.elapsedMicroseconds / 1000,
      'decideUs': p0.decideMicros,
      'buildUs': p0.buildMicros,
      'paragraphs': p0.paragraphCount,
      'frames': summarize(await fl.stop()),
    };
    result['rssAfterFirstMb'] = rssMb();

    // 2. flip with prefetch: wait until the next page is prepared (idle-time tasks), then
    //    flip; the flip frame should only paint.
    final flipFrames = <int>{};
    final flipAt = <int, int>{}; // frame number -> Timeline.now at the flip
    final waits = <int>[];
    var notReady = 0;
    var peak = rssMb();
    final rssTrend = <List<num>>[];
    final n = math.min(opt.flips, widget.refs.length - 1);
    final fl2 = FrameLog()..start();
    for (var j = 1; j <= n; j++) {
      waits.add(await _waitReady(j, pump: opt.pump));
      if (cache.peek(j) == null) notReady++;
      final t0 = Timeline.now;
      setState(() => index = j);
      cache.focus(j);
      final c = Completer<int>();
      SchedulerBinding.instance.addPostFrameCallback((_) => c.complete(frameNumber));
      final fn = await c.future;
      flipFrames.add(fn);
      flipAt[fn] = t0;
      await SchedulerBinding.instance.endOfFrame;
      peak = math.max(peak, rssMb());
      if (j % 25 == 0) rssTrend.add([j, (rssMb() * 10).round() / 10]);
    }
    final all = await fl2.stop();
    final flips = all.where((f) => flipFrames.contains(f.frameNumber)).toList();
    final others = all.where((f) => !flipFrames.contains(f.frameNumber)).toList();
    waits.sort();
    final lat = [
      for (final f in flips) (f.timestampInMicroseconds(ui.FramePhase.rasterFinish) - flipAt[f.frameNumber]!) / 1000,
    ]..sort();
    double q(List<double> v, double x) => v.isEmpty ? 0 : v[math.min(v.length - 1, (x * v.length).floor())];
    result['flip'] = {
      'pages': n,
      'flipFrames': summarize(flips),
      'matched': flips.length,
      'flipToRasterEndMsMed': q(lat, .5),
      'flipToRasterEndMsP90': q(lat, .9),
      'otherFrames': summarize(others),
      'notReady': notReady,
      'waitMsMed': waits.isEmpty ? 0 : waits[waits.length >> 1] / 1000,
      'rssPeakMb': peak,
      'rssEndMb': rssMb(),
      'rssTrend': rssTrend,
    };

    if (opt.zoom) {
      await settle(10);
      // 3. zoom cycle 1 -> 8 -> 1 around a moving point, 60 steps per second (4 s)
      final fl3 = FrameLog()..start();
      final snaps0 = _ro?.snapshotCount ?? 0;
      await zoomCycle((m) => ctl.value = m, view);
      result['zoom'] = {
        ...summarize(await fl3.stop()),
        'snapshots': (_ro?.snapshotCount ?? 0) - snaps0,
        'rssPeakMb': _phasePeak,
      };
      // 4. pan at fixed zoom levels (glyphs warm): 2 s each
      for (final z in [4.0, 8.0]) {
        ctl.value = _zoomAt(z, Offset(view.width * 0.3, view.height * 0.3));
        await pumpFor(400); // past the viewport's scale settle delay
        final fl4 = FrameLog()..start();
        await pan(z);
        result['pan${z.toInt()}x'] = {
          ...summarize(await fl4.stop()),
          'paintedElements': cache.peek(index)?.lastPaintedCount,
          'usedRecording': cache.peek(index)?.lastPaintUsedRecording,
          'rssPeakMb': _phasePeak,
        };
      }
      ctl.value = Matrix4.identity();
      await pumpFor(400);
      result['rssAfterZoomMb'] = rssMb();
    }
    result['maxRssMb'] = maxRssMb();

    // 5. idle memory with one page shown
    await settle(30);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    result['rssIdleMb'] = rssMb();

    if (opt.mem > 0) await _memory(opt.mem);
    _write();
    exit(0);
  }

  Matrix4 _zoomAt(double z, Offset c) => Matrix4.identity()
    ..translateByDouble(c.dx, c.dy, 0, 1)
    ..scaleByDouble(z, z, 1, 1)
    ..translateByDouble(-c.dx, -c.dy, 0, 1);

  double _phasePeak = 0;

  Future<void> zoomCycle(void Function(Matrix4) set, Size view) async {
    _phasePeak = 0;
    const steps = 240;
    final start = DateTime.now();
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final z = 1 + 7 * math.sin(t * math.pi);
      set(_zoomAt(z, Offset(view.width * (0.3 + 0.4 * t), view.height * 0.4)));
      final due = start.add(Duration(microseconds: (i * 1e6 / 60).round()));
      final wait = due.difference(DateTime.now());
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      await nextFrame();
      _phasePeak = math.max(_phasePeak, rssMb());
    }
    set(Matrix4.identity());
  }

  /// Pans across the page at zoom [z] for 120 frames.
  Future<void> pan(double z) async {
    _phasePeak = 0;
    final pageH = view.width * 1.48;
    for (var i = 0; i <= 120; i++) {
      final t = i / 120;
      // scene point at the viewport's top-left moves diagonally over the page
      final sx = view.width * (1 - 1 / z) * t;
      final sy = (pageH - view.height / z) * (0.2 + 0.6 * t);
      ctl.value = Matrix4.identity()
        ..scaleByDouble(z, z, 1, 1)
        ..translateByDouble(-sx, -sy, 0, 1);
      await nextFrame();
      _phasePeak = math.max(_phasePeak, rssMb());
    }
  }

  /// Retained memory of [count] prepared pages: RSS before, with all kept, after dispose.
  Future<void> _memory(int count) async {
    await settle(5);
    final before = rssMb();
    final kept = <DafPreparedPage>[];
    var paragraphs = 0;
    final start = math.min(200, widget.refs.length - count);
    for (var i = 0; i < count; i++) {
      final page = await widget.db.load(widget.refs[start + i]);
      final p = DafPreparedPage.prepare(page);
      paragraphs += p.paragraphCount;
      kept.add(p);
      if (i % 5 == 0) await nextFrame();
    }
    await settle(10);
    final held = rssMb();
    for (final p in kept) {
      p.dispose();
    }
    kept.clear();
    await settle(30);
    await Future<void>.delayed(const Duration(milliseconds: 1000));
    final after = rssMb();
    result['memory'] = {
      'pages': count,
      'paragraphs': paragraphs,
      'rssBeforeMb': before,
      'rssHeldMb': held,
      'rssAfterDisposeMb': after,
      'perPageMb': (held - before) / count,
      'perParagraphKb': (held - before) * 1024 / paragraphs,
    };
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF6B6257),
      child: ListenableBuilder(
        listenable: cache,
        builder: (context, _) {
          final page = cache.peek(index);
          return LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth;
              viewport?.viewportSize = c.biggest;
              if (page == null) return const SizedBox();
              final size = Size(w, w * page.size.height / page.size.width);
              return InteractiveViewer(
                transformationController: ctl,
                constrained: false,
                minScale: 1,
                maxScale: 10,
                child: SizedBox.fromSize(
                  size: size,
                  child: DafPageView(key: _pageKey, page: page, viewport: viewport, scaleSnapshot: opt.snap),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
