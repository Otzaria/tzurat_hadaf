"""Build the narrow square cut from the locally mended Mekorot Vilna."""
from pathlib import Path
import sys

import numpy as np
from fontTools.misc.fixedTools import otRound
from fontTools.pens.basePen import BasePen
from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

HERE = Path(__file__).resolve().parent
SOURCE = HERE / "MesaderVilna-2.ttf"
FINAL = HERE / "MesaderVilnaNarrow-Regular.ttf"
ALPHABET = "אבגדהוזחטיכלמנסעפצקרשתךםןףץ"
PROFILES = {
    "uniform": (1.00, False),
    "moderate": (0.84, True),
    "narrow": (1.00, True),
    "strong": (1.24, True),
}


class Segments(BasePen):
    def __init__(self, glyph_set):
        super().__init__(glyph_set)
        self.contours = []

    def _moveTo(self, point):
        self.start = self.last = point
        self.contours.append([])

    def _lineTo(self, end):
        self.contours[-1].append(np.array([self.last, end], dtype=float))
        self.last = end

    def _qCurveToOne(self, control, end):
        self.contours[-1].append(np.array([self.last, control, end], dtype=float))
        self.last = end

    def _closePath(self):
        if not self.contours[-1]:
            self.contours.pop()
            return
        if self.last != self.start:
            self._lineTo(self.start)


def evaluate(points, t):
    t = np.asarray(t)[..., None]
    if len(points) == 2:
        return (1 - t) * points[0] + t * points[1]
    return (1 - t)**2 * points[0] + 2*t*(1-t)*points[1] + t**2 * points[2]


def outline(glyph_set, name):
    bounds = BoundsPen(glyph_set)
    segments = Segments(glyph_set)
    glyph_set[name].draw(bounds)
    glyph_set[name].draw(segments)
    return bounds.bounds, segments.contours


def filled_rows(contours, ys):
    """Return nonzero-winding ink intervals across each horizontal slice."""
    points = np.vstack([
        evaluate(seg, np.linspace(0, 1, 2 if len(seg) == 2 else 37))
        for contour in contours for seg in contour
    ])
    # Build edges within each segment, so different contours never join.
    lengths = [2 if len(seg) == 2 else 37 for contour in contours for seg in contour]
    mask = np.ones(len(points)-1, dtype=bool)
    mask[np.cumsum(lengths)[:-1]-1] = False
    a, b = points[:-1][mask], points[1:][mask]
    for y in ys:
        use = (a[:, 1] <= y) != (b[:, 1] <= y)
        p, q = a[use], b[use]
        dy = q[:, 1] - p[:, 1]
        xs = p[:, 0] + (y - p[:, 1]) * (q[:, 0] - p[:, 0]) / dy
        winding = 0
        intervals = []
        for x, step in sorted(zip(xs, np.sign(dy))):
            before = winding
            winding += step
            if before == 0:
                left = x
            elif winding == 0 and x > left:
                intervals.append((left, x))
        yield intervals


def target_reduction(width):
    # Small heads and single stems have little span to give up.
    t = np.clip((width-390)/480, 0, 1)
    return .017 + .086*t*t*(3-2*t)


def compression_speed(xs, contours, box, reduction):
    """Protect recurring thin ink sections and the narrow white gaps beside them."""
    _, bottom, _, top = box
    ys = bottom + (np.arange(108)+.5)*(top-bottom)/108
    protection = np.zeros_like(xs)
    for spans in filled_rows(contours, ys):
        for left, right in spans:
            distance = np.maximum(0, np.maximum(left-xs, xs-right))
            short = np.exp(-((right-left)/265)**2)
            protection += short*np.exp(-.5*(distance/33)**2)
        for (_, left), (right, _) in zip(spans, spans[1:]):
            distance = np.maximum(0, np.maximum(left-xs, xs-right))
            protection += .44*np.exp(-((right-left)/138)**2)*np.exp(-.5*(distance/26)**2)
    protection /= len(ys)
    softness = np.exp(-11*protection)
    # Bound the greatest local loss of width. Smooth saturation lets the
    # reduction be redistributed without corners in the transform.
    low, high = 0, 100
    limit = .24
    for _ in range(32):
        gain = (low+high)/2
        loss = limit * (-np.expm1(-gain*softness))
        mean = np.trapezoid(loss, xs)/(xs[-1]-xs[0])
        if mean < reduction:
            low = gain
        else:
            high = gain
    return 1-loss


class HorizontalMap:
    def __init__(self, box, contours, strength, protect):
        left, _, right, _ = box
        self.xs = np.linspace(left, right, 161)
        reduction = strength * target_reduction(right-left)
        self.speed = (
            compression_speed(self.xs, contours, box, reduction)
            if protect else np.full_like(self.xs, 1-reduction)
        )
        self.step = self.xs[1] - self.xs[0]
        self.width = right-left
        self.positions = left + np.r_[0, np.cumsum((self.speed[:-1]+self.speed[1:])*self.step/2)]

    def __call__(self, x):
        t = (np.asarray(x)-self.xs[0])/self.step
        i = np.minimum(np.clip(t, 0, len(self.xs)-1).astype(int), len(self.xs)-2)
        u = np.clip(t-i, 0, 1)
        value = self.positions[i] + self.step * (
            self.speed[i]*u + (self.speed[i+1]-self.speed[i])*u*u/2
        )
        return value + self.step*(np.minimum(t, 0)*self.speed[0]
                                  + np.maximum(t-i-1, 0)*self.speed[-1])


def draw_segment(pen, points, horizontal_map, first=0., last=1.):
    # Preserve the source y polynomial. Fit only the quadratic x control,
    # subdividing wherever the smooth map bends more than the grid can express.
    t = np.linspace(0, 1, 9)
    original = evaluate(points, first + (last-first)*t)
    x = horizontal_map(original[:, 0])
    x0, x1 = x[0], x[-1]
    y1 = original[-1, 1]
    if len(points) == 2 and (
        points[0, 0] == points[1, 0] or points[0, 1] == points[1, 1]
        or np.max(abs(x-np.linspace(x0, x1, len(t)))) < .33
    ):
        point = otRound(x1), otRound(y1)
        if point != pen.points[-1]:
            pen.lineTo(point)
        return
    linear = (1-t)**2*x0 + t*t*x1
    middle = 2*t*(1-t)
    cx = np.dot(middle, x-linear)/np.dot(middle, middle)
    if np.max(abs(linear+middle*cx-x)) > .46:
        split = (first+last)/2
        draw_segment(pen, points, horizontal_map, first, split)
        draw_segment(pen, points, horizontal_map, split, last)
        return
    cy = 2*original[4, 1] - (original[0, 1]+y1)/2
    pen.qCurveTo((otRound(cx), otRound(cy)), (otRound(x1), otRound(y1)))


def remap(contours, horizontal_map):
    pen = TTGlyphPen(None)
    for contour in contours:
        x, y = contour[0][0]
        pen.moveTo((otRound(horizontal_map(x)), otRound(y)))
        for points in contour:
            draw_segment(pen, points, horizontal_map)
        pen.closePath()
    return pen.glyph()


def rename(font):
    name = font["name"]
    values = {
        1: "Mesader Vilna Narrow", 2: "Regular", 3: "Mesader Vilna Narrow Regular 1.000",
        4: "Mesader Vilna Narrow Regular", 5: "Version 1.000", 6: "MesaderVilnaNarrow-Regular",
        10: "Narrow square Hebrew cut from Mesader Vilna 2, based on Mekorot Vilna.",
        16: "Mesader Vilna Narrow", 17: "Regular",
    }
    for key, value in values.items():
        records = [r for r in name.names if r.nameID == key]
        for record in records:
            name.setName(value, key, record.platformID, record.platEncID, record.langID)
        if not records:
            name.setName(value, key, 3, 1, 0x409)
    for record in [r for r in name.names if r.nameID == 0]:
        notice = record.toUnicode() + "\nHebrew outlines narrowed for Mesader Vilna Narrow, 2026-12-30."
        name.setName(notice, 0, record.platformID, record.platEncID, record.langID)


def build(profile, destination):
    font = TTFont(SOURCE, recalcTimestamp=False)
    assert font["head"].unitsPerEm == 2048
    cmap = font.getBestCmap()
    names = {cmap[ord(c)] for c in ALPHABET}
    names.update(name for u, name in cmap.items() if 0xFB1D <= u <= 0xFB4F)
    glyf = font["glyf"]
    metrics = font["hmtx"]
    glyphs = font.getGlyphSet()
    geometry = {name: outline(glyphs, name) for name in sorted(names)}
    for name, (box, contours) in geometry.items():
        if not box or not metrics[name][0]:
            continue
        mapping = HorizontalMap(box, contours, *PROFILES[profile])
        glyph = remap(contours, mapping)
        glyph.recalcBounds(glyf)
        old = glyf[name]
        # Retain both side bearings to preserve the breathing room inside words.
        advance, left = metrics[name]
        glyph.coordinates.translate((old.xMin-glyph.xMin, 0))
        glyph.recalcBounds(glyf)
        advance += glyph.xMax-old.xMax
        glyf[name] = glyph
        metrics[name] = advance, left
    rename(font)
    font.save(destination)


if __name__ == "__main__":
    if "--trials" in sys.argv:
        for profile in PROFILES:
            build(profile, HERE / "work" / f"{profile}.ttf")
    else:
        build(sys.argv[1] if len(sys.argv) > 1 else "narrow", FINAL)
