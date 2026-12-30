"""Adjust contrast on the existing Narrow outlines, at the same advances."""
from dataclasses import dataclass
import sys

import numpy as np
from fontTools.misc.fixedTools import otRound
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

sys.dont_write_bytecode = True
from narrow_vilna import ALPHABET, FINAL, HERE, evaluate, outline

WORK = HERE / "work"
JOIN_LETTERS = "בכמטםספש"


@dataclass(frozen=True)
class Weight:
    name: str
    roof_inset: float
    stem_support: float
    joint_support: float

    @property
    def postscript(self):
        return "MesaderVilnaNarrow" + self.name + "-Regular"


BALANCED = Weight("Balanced", 15, 2.8, 4.5)
LIGHT = Weight("Light", 23, 3.1, 4.5)


def smooth(t):
    t = np.clip(t, 0, 1)
    return t*t*(3-2*t)


def unit(v):
    return v/np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-8)


def det(a, b):
    return a[..., 0]*b[..., 1]-a[..., 1]*b[..., 0]


def sample_segment(seg):
    length = np.linalg.norm(np.diff(seg, axis=0), axis=1).sum()
    t = np.linspace(0, 1, max(9, int(np.ceil(length/5))+1))
    points = evaluate(seg, t)
    if len(seg) == 2:
        tangent = np.broadcast_to(seg[-1]-seg[0], points.shape)
    else:
        tangent = evaluate(np.diff(seg, axis=0), t)
        tangent[np.linalg.norm(tangent, axis=1) < 1e-6] = seg[-1]-seg[0]
    tangent = unit(tangent)
    return t, points, tangent[:, ::-1]*[1, -1]


def first_exit(points, normals, edges):
    """Distance to the next contour edge along the interior normal."""
    starts, vectors = edges
    result = []
    chunks = max(1, (len(points)+63)//64)
    for p, normal in zip(np.array_split(points, chunks), np.array_split(normals, chunks), strict=True):
        q = starts[None, :, :]-p[:, None, :]
        den = det(normal[:, None, :], vectors)
        valid = abs(den) > 1e-7
        div = np.where(valid, den, 1)
        along = det(q, vectors)/div
        across = det(q, normal[:, None, :])/div
        valid &= (across >= 0) & (across <= 1) & (along > 1.5)
        result.extend(np.min(np.where(valid, along, 440), axis=1).clip(0, 440))
    return np.asarray(result)


def smooth_along_contour(values, points):
    # Average over short distances in the outline, independent of which
    # parts of the original glyph have many short quadratic segments.
    ds = np.r_[0, np.cumsum(np.linalg.norm(np.diff(points, axis=0), axis=1))]
    span = ds[-1]+np.linalg.norm(points[0]-points[-1])
    taps = np.arange(-24, 25, 4)
    weights = np.exp(-.5*(taps/10)**2)
    return np.average([np.interp((ds+t)%span, np.r_[ds, span], np.r_[values, values[0]])
                       for t in taps], axis=0, weights=weights)


def joint_region(points, box, joint_start):
    left, bottom, right, top = box
    x, y = ((points-np.array([left, bottom]))/[right-left, top-bottom]).T
    return smooth((x-joint_start)/.14)*smooth((y-.10)/.09)*smooth((.49-y)/.10)


def displace(samples, box, joint_start, profile):
    starts = np.vstack([points[:-1] for contour in samples for _, points, _ in contour])
    ends = np.vstack([points[1:] for contour in samples for _, points, _ in contour])
    edges = starts, ends-starts
    moved = []
    for contour in samples:
        points = np.vstack([p[:-1] for _, p, _ in contour])
        normals = np.vstack([n[:-1] for _, _, n in contour])
        thickness = smooth_along_contour(first_exit(points, normals, edges), points)
        inset = profile.roof_inset*smooth((thickness-76)/143)
        support = profile.stem_support*smooth((thickness-17)/48)*smooth((315-thickness)/125)
        if joint_start is not None:
            joint = joint_region(points, box, joint_start)
            inset *= 1-.96*joint
            support += profile.joint_support*joint*smooth((190-thickness)/105)
        coefficients = np.c_[-support, inset]
        start = 0
        pieces = []
        for i, (t, p, n) in enumerate(contour):
            end = start+len(p)-1
            j = end % len(points)
            scales = np.vstack((coefficients[start:end], coefficients[j]))
            delta = scales*n
            distances = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]
            reach = min(20, distances[-1]*.45)
            for k, other in ((0, contour[i-1][2][-1]), (-1, contour[(i+1)%len(contour)][2][0])):
                miter = (n[k]+other)/max(.90, 1+np.dot(n[k], other))
                distance = abs(distances-distances[k])
                delta += smooth(1-distance/reach)[:, None]*scales[k]*(miter-n[k])
            pieces.append((t, p, p+delta))
            start = end
        moved.append(pieces)
    return moved


def draw_fit(pen, t, p):
    """Follow the shifted curve with quadratics, refining only as needed."""
    start, end = p[0], p[-1]
    end_point = tuple(map(otRound, end))
    if len(t) <= 2:
        if end_point != pen.points[-1]:
            pen.lineTo(end_point)
        return
    t = ((t-t[0])/(t[-1]-t[0]))[:, None]
    middle = 2*t*(1-t)
    endpoints = (1-t)**2*start+t**2*end
    control = ((p-endpoints)*middle).sum(axis=0)/(middle**2).sum()
    control_point = tuple(map(otRound, control))
    err = np.linalg.norm(endpoints+middle*control-p, axis=1)
    if np.max(err) > .98:
        split = min(len(t)-2, max(1, len(t)//2))
        draw_fit(pen, t[:split+1, 0], p[:split+1])
        draw_fit(pen, t[split:, 0], p[split:])
    elif np.max(np.linalg.norm((1-t)*start+t*end-p, axis=1)) < .54:
        if end_point != pen.points[-1]:
            pen.lineTo(end_point)
    else:
        pen.qCurveTo(control_point, end_point)


def redraw(box, contours, joint_start, profile):
    samples = [[sample_segment(seg) for seg in contour if np.any(seg != seg[0])]
               for contour in contours]
    moved = displace(samples, box, joint_start, profile)
    all_points = np.vstack([q for contour in moved for _, _, q in contour])
    lo, hi = all_points.min(axis=0), all_points.max(axis=0)
    left, bottom, right, top = box
    x_shift = (left+right-lo[0]-hi[0])/2
    y_scale = (top-bottom)/(hi[1]-lo[1])
    pen = TTGlyphPen(None)
    for contour in moved:
        for i, (t, original, p) in enumerate(contour):
            p[:, 0] += x_shift
            p[:, 1] = bottom+(p[:, 1]-lo[1])*y_scale
            if joint_start is not None:
                # Hold the original vertical placement of the fragile join
                # while the tops and bottoms retain the original overall height.
                p[:, 1] += joint_region(original, box, joint_start)*(original[:, 1]-p[:, 1])
            if i == 0:
                pen.moveTo(tuple(map(otRound, p[0])))
            draw_fit(pen, t, p)
        pen.closePath()
    return pen.glyph()


def rename(font, profile):
    name = font["name"]
    family = f"Mesader Vilna Narrow {profile.name}"
    names = {1: family, 3: f"{family} Regular 1.000", 4: f"{family} Regular",
             6: profile.postscript, 16: family,
             10: "Mekorot Vilna Hebrew outlines narrowed and adjusted in contrast for Taanis 5a."}
    for rec in list(name.names):
        if rec.nameID in names:
            value = names[rec.nameID]
        elif rec.nameID == 0:
            value = (rec.toUnicode()+f"\nHebrew stroke contrast adjusted for {family}, 2026-12-30.")
        else:
            continue
        name.setName(value, rec.nameID, rec.platformID, rec.platEncID, rec.langID)


def build(profile, dest):
    with TTFont(FINAL, recalcTimestamp=False) as font:
        cmap = font.getBestCmap()
        targets = {cmap[ord(c)] for c in ALPHABET}
        targets.update(name for u, name in cmap.items() if 0xFB1D <= u <= 0xFB4F)
        # Shin's right stroke slopes farther toward the middle at the foot.
        joints = {cmap[ord(c)]: (.51 if c == "ש" else .64) for c in JOIN_LETTERS}
        glyf, metrics, glyphs = font["glyf"], font["hmtx"], font.getGlyphSet()
        geometry = {name: outline(glyphs, name) for name in sorted(targets)}
        for name, (box, contours) in geometry.items():
            advance, _ = metrics[name]
            if not box or not advance:
                continue
            glyph = redraw(box, contours, joints.get(name), profile)
            glyph.recalcBounds(glyf)
            glyf[name] = glyph
            metrics[name] = advance, glyph.xMin
        rename(font, profile)
        font.save(dest)


if __name__ == "__main__":
    WORK.mkdir(exist_ok=True)
    for weight in (BALANCED, LIGHT):
        file = WORK/f"{weight.postscript}.ttf"
        build(weight, file)
        print(file.name, flush=True)
