"""Mesader Rashi: Mekorot-Rashi made narrower by one rule for every letter.

    python narrow_rashi.py Mekorot-Rashi.ttf OUT.ttf [strength]

strength 0.35 is Mesader Rashi E (the file in ../font-files), 1.0 is the narrower Mesader Rashi D.
Needs: fonttools, numpy, opencv-python. The rule is explained in ../AGENT.md.
"""
import json
import sys
from pathlib import Path

import cv2 as cv
import numpy as np
from fontTools.otlLib.builder import buildPairPosGlyphsSubtable, buildValue
from fontTools.pens.basePen import BasePen
from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont
from fontTools.ttLib.scaleUpem import scale_upem
from fontTools.ttLib.tables import otTables

UPM = 2048
GRID = UPM / 1000
EM_SCALE = UPM / 1000
DENSE_ERROR = 0.032
BASE = None  # set in main
ALPHABET = tuple(map(chr, range(0x5D0, 0x5EB)))
# The white between each pair of letters, measured on the 1886 print (Duke scan, Taanis 5a).
REF = json.loads((Path(__file__).resolve().parent / "spacing-1886.json").read_text(encoding="utf-8"))


class SegmentsPen(BasePen):
    def __init__(self, glyph_set):
        super().__init__(glyph_set)
        self.contours=[]
        self.active=[]

    def _moveTo(self, p):
        self.start=p
        self.current=p
        self.active=[]

    def _lineTo(self, p):
        if p!=self.current:
            self.active.append(np.array([self.current,p],dtype=float))
        self.current=p

    def _qCurveToOne(self, control, p):
        if p!=self.current or control!=p:
            self.active.append(np.array([self.current,control,p],dtype=float))
        self.current=p

    def _closePath(self):
        self._lineTo(self.start)
        if self.active:
            self.contours.append(self.active)

    def _endPath(self):
        self._closePath()


def glyph_segments(glyphs,name):
    p=SegmentsPen(glyphs)
    glyphs[name].draw(p)
    return p.contours


def analytic(points,t,a,b):
    t=np.asarray(t)[:,None]
    e=1-t
    if len(points)==2:
        position=e*points[0]+t*points[1]
        derivative=np.broadcast_to(points[1]-points[0],position.shape)
    else:
        position=e*e*points[0]+2*e*t*points[1]+t*t*points[2]
        left,right=np.diff(points,axis=0)
        if not np.any(left):
            left=right
        if not np.any(right):
            right=left
        derivative=2*(e*left+t*right)
    norm=unit(derivative[:,::-1]*[-1,1])
    displacement=(norm*norm)@[a,b]
    return position+norm*displacement[:,None]


def unit(vec):
    magnitude=np.linalg.norm(vec,axis=-1,keepdims=True)
    return vec / np.where(magnitude>1e-10,magnitude,1)


def dense(points,a,b):
    step=max(2,int(np.ceil(np.linalg.norm(np.diff(points,axis=0),axis=1).sum()/2)))
    t=np.linspace(0,1,step+1)
    coords=analytic(points,t,a,b)
    for i in range(10):
        dt=np.diff(t)
        probe=(t[:-1,None]+dt[:,None]*[.25,.5,.75]).ravel()
        tested=analytic(points,probe,a,b).reshape(-1,3,2)
        chord=coords[:-1,None,:]+np.diff(coords,axis=0)[:,None,:]*np.array([.25,.5,.75])[None,:,None]
        bad=np.linalg.norm(tested-chord,axis=-1).max(axis=1)>DENSE_ERROR
        if not bad.any():
            break
        t=np.sort(np.r_[t,((t[:-1]+t[1:])*.5)[bad]])
        coords=analytic(points,t,a,b)
    return coords


def outline_bounds(font):
    glyphs = font.getGlyphSet()
    result = {}
    for glyph in font.getGlyphOrder():
        pen = BoundsPen(glyphs)
        glyphs[glyph].draw(pen)
        if pen.bounds is not None:
            result[glyph] = pen.bounds
    return result


def reduction(width, strength):
    # Keep naturally narrow letters and small signs close to their full width.
    z = float(np.clip((width-95)/440, 0, 1))
    return strength * (.028+.105*z*z*(3-2*z))


def resistance(contours, bounds, nx=121):
    left, bottom, right, top = bounds
    x = np.linspace(left, right, nx)
    resist = np.zeros(nx)
    count = 132
    polygons = [np.vstack([dense(curve,0,0)[:-1] for curve in contour]) for contour in contours]
    for y in np.linspace(bottom,top,count,endpoint=False)+(top-bottom)/(2*count):
        edges = []
        for polygon in polygons:
            tail = np.roll(polygon,-1,axis=0)
            cut = (polygon[:,1] <= y) != (tail[:,1] <= y)
            p,q = polygon[cut],tail[cut]
            edges.extend(p[:,0]+(y-p[:,1])*(q[:,0]-p[:,0])/(q[:,1]-p[:,1]))
        edges.sort()
        for a,b in zip(edges[::2],edges[1::2]):
            # Protect the full cross section of a stem and its nearby curved shoulders.
            weight = np.exp(-((b-a)/152)**2)
            dist = np.maximum(np.maximum(a-x,x-b),0)
            resist += weight*np.exp(-.5*(dist/15)**2)
    resist /= count
    # Preserve the balance of side forms even when the ink distribution is asymmetric.
    resist = .70*resist+.30*resist[::-1]
    return cv.GaussianBlur(resist[None,:],(0,0),sigmaX=max(2,27/(right-left)*(nx-1)))[0]


class HorizontalMap:
    def __init__(self, contours, bounds, advance, method, strength):
        self.left,_,right,_ = bounds
        self.width = right-self.left
        self.take = reduction(self.width,strength)
        t = np.linspace(0,1,121)
        if method == 'Linear':
            derivative = np.full(t.shape,1-self.take)
        elif method == 'Middle':
            derivative = 1-self.take*(.46+3.24*t*(1-t))
        else:
            r = resistance(contours,bounds) if self.width>1 else np.zeros_like(t)
            softness = .20 + .80*np.exp(-4.2*r)
            softness = .19*(.5+3*t*(1-t))+.81*softness
            softness /= np.trapezoid(softness,t)
            strongest = self.take*softness
            # Limit the minimum local scale and redistribute any excess smoothly.
            if strongest.max()>.214:
                contrast = (.214-self.take)/(strongest.max()-self.take)
                strongest = self.take+contrast*(strongest-self.take)
            derivative = 1-strongest
        self.derivative = derivative
        self.values = np.r_[0,np.cumsum((derivative[:-1]+derivative[1:])/2/(len(t)-1))]
        self.origin = self.left*(1-.64*self.take) if advance else -float(self._offset(0))
        assert derivative.min()>.77

    def _offset(self,x):
        if not self.width:
            return np.zeros_like(x)
        t=(np.asarray(x)-self.left)/self.width
        u=np.clip(t,0,1)*(len(self.values)-1)
        idx=np.minimum(u.astype(int),len(self.values)-2)
        local=u-idx
        slope=self.derivative[idx]
        accel=self.derivative[idx+1]-slope
        f=self.values[idx]+(slope*local+.5*accel*local**2)/(len(self.values)-1)
        return self.width*(f+np.minimum(t,0)*self.derivative[0]+np.maximum(t-1,0)*self.derivative[-1])

    def __call__(self,x):
        return self.origin+self._offset(x)


def bezier(points,t):
    t=np.asarray(t)[...,None]
    r=1-t
    if len(points)==2:
        return r*points[0]+t*points[1]
    return r**2*points[0]+2*r*t*points[1]+t**2*points[2]


def split_parameters(points):
    if len(points)==2:
        return [0.,1.]
    slope=points[1]-points[0]
    change=points[2]-points[1]-slope
    use=np.abs(change)>1e-9
    turns=-slope[use]/change[use]
    return [0.,*sorted(set(v for v in turns if 1e-8<v<1-1e-8)),1.]


def draw_curve(pen,points,warp,first,last):
    start,end=bezier(points,[first,last])
    x0,x1=warp([start[0],end[0]])
    if abs(end[1]-start[1])<1e-7 or abs(end[0]-start[0])<1e-7:
        # At all segment boundaries x and y are separately monotone.
        pen.lineTo((x1,end[1]))
        return
    t=np.linspace(0,1,9)
    natural=bezier(points,first+(last-first)*t)
    x=warp(natural[:,0])
    two=2*t*(1-t)
    linear=(1-t)**2*x0+t*t*x1
    control=np.clip(np.dot(two,x-linear)/np.dot(two,two),min(x0,x1),max(x0,x1))
    error=max(abs(linear+two*control-x))
    cy=2*natural[4,1]-.5*(start[1]+end[1])
    if error>.069:
        middle=(first+last)*.5
        draw_curve(pen,points,warp,first,middle)
        draw_curve(pen,points,warp,middle,last)
    elif len(points)==2 and max(abs(x-np.linspace(x0,x1,9)))<.045:
        pen.lineTo((x1,end[1]))
    else:
        pen.qCurveTo((control,cy),(x1,end[1]))


class SnapPen(TTGlyphPen):
    @staticmethod
    def snap(point):
        return tuple(int(round(v*GRID)) for v in point)

    def moveTo(self,pt):
        super().moveTo(self.snap(pt))

    def lineTo(self,pt):
        if self.snap(pt)!=self.points[-1]:
            super().lineTo(self.snap(pt))

    def qCurveTo(self,*points):
        super().qCurveTo(*(self.snap(p) for p in points))


def transform_outline(contours, warp):
    pen = SnapPen(None)
    for contour in contours:
        x,y = contour[0][0]
        pen.moveTo((warp(x),y))
        for points in contour:
            stops=split_parameters(points)
            for first,last in zip(stops,stops[1:]):
                draw_curve(pen,points,warp,first,last)
        pen.closePath()
    return pen.glyph()


def position_anchors(font, warps):
    def map_anchors(coverage,records,key):
        for glyph,record in zip(coverage.glyphs,records):
            warp=warps.get(glyph)
            if warp is None:
                continue
            anchors=getattr(record,key)
            for anchor in anchors if isinstance(anchors,list) else [anchors]:
                if anchor is not None:
                    anchor.XCoordinate=round(float(warp(anchor.XCoordinate/GRID))*GRID)
                    if anchor.Format==2:
                        anchor.Format=1
                        del anchor.AnchorPoint
    for lookup in font['GPOS'].table.LookupList.Lookup:
        for sub in lookup.SubTable:
            if isinstance(sub,otTables.MarkBasePos):
                map_anchors(sub.BaseCoverage,sub.BaseArray.BaseRecord,'BaseAnchor')
                map_anchors(sub.MarkCoverage,sub.MarkArray.MarkRecord,'MarkAnchor')
            elif isinstance(sub,otTables.MarkMarkPos):
                map_anchors(sub.Mark1Coverage,sub.Mark1Array.MarkRecord,'MarkAnchor')
                map_anchors(sub.Mark2Coverage,sub.Mark2Array.Mark2Record,'Mark2Anchor')


def add_kerning(font,original,old_bounds,new_bounds):
    cmap=font.getBestCmap()
    ot=font['GPOS'].table
    pair_values={}
    for first in ALPHABET:
        left=cmap[ord(first)]
        for second in ALPHABET:
            right=cmap[ord(second)]
            pair=first+second
            base=old_bounds[left][0]+original['hmtx'][right][0]-old_bounds[right][2]
            raw,n,lines=REF['print']['gaps'].get(pair,(0,0,0))
            # Use the ink-spread allowance from the same Duke scan measurements as A-C.
            press=raw+.5*REF['print']['fu_per_px']
            confidence=min(1,lines/5)
            nominal=.945*base
            target=nominal+.51*confidence*(press-nominal)
            target=float(np.clip(target,max(70,.81*base),1.04*base))
            actual=new_bounds[left][0]+font['hmtx'][right][0]-new_bounds[right][2]
            adjust=round(target*GRID-actual)
            if adjust:
                pair_values[left,right]=(buildValue({'XPlacement':adjust,'XAdvance':adjust}),None)
    lookup=otTables.Lookup()
    lookup.LookupType=2
    lookup.LookupFlag=8
    lookup.SubTable=[buildPairPosGlyphsSubtable(pair_values,font.getReverseGlyphMap())]
    lookup.SubTableCount=1
    rec=otTables.FeatureRecord()
    rec.FeatureTag='kern'
    rec.Feature=otTables.Feature()
    rec.Feature.FeatureParams=None
    rec.Feature.LookupListIndex=[len(ot.LookupList.Lookup)]
    rec.Feature.LookupCount=1
    ot.LookupList.Lookup.append(lookup)
    ot.LookupList.LookupCount=len(ot.LookupList.Lookup)
    insertion=next((i for i,item in enumerate(ot.FeatureList.FeatureRecord) if item.FeatureTag>'kern'),len(ot.FeatureList.FeatureRecord))
    ot.FeatureList.FeatureRecord.insert(insertion,rec)
    ot.FeatureList.FeatureCount=len(ot.FeatureList.FeatureRecord)
    for entry in ot.ScriptList.ScriptRecord:
        for lang in [entry.Script.DefaultLangSys,*[x.LangSys for x in entry.Script.LangSysRecord]]:
            if lang is None:
                continue
            lang.FeatureIndex=sorted([insertion,*[i+(i>=insertion) for i in lang.FeatureIndex]])
            lang.FeatureCount=len(lang.FeatureIndex)
            if lang.ReqFeatureIndex!=65535 and lang.ReqFeatureIndex>=insertion:
                lang.ReqFeatureIndex+=1


def credit(font,tag):
    workshop='Mesader' if tag=='D' else 'Mesader trial'
    family=f'{workshop} Rashi'
    label=f'{family} {tag}'
    name=font['name']
    copyright=name.getDebugName(0)
    ps=f'MesaderRashi-{tag}'
    items={1:label,2:'Regular',3:f'{ps};1.000;Mekorot-Rashi-000.003',4:label,5:'Version 1.000',6:ps,
           10:'Modified from Mekorot-Rashi 000.003, FontForge 14-1-2013. Horizontally remapped outlines and revised spacing. '+copyright,
           13:'LaTeX Project Public License 1.3c (LPPL). Modified work based on Mekorot-Rashi.',
           14:'https://www.latex-project.org/lppl/lppl-1-3c/',16:family,17:tag}
    for idx,value in items.items():
        name.setName(value,idx,1,0,0)
        name.setName(value,idx,3,1,0x409)


def construct(method,strength,path,subset=None):
    old=TTFont(BASE)
    font=TTFont(BASE)
    scale_upem(font,UPM)
    original_bounds=outline_bounds(old)
    source_glyphs=old.getGlyphSet()
    cmap=old.getBestCmap()
    wanted={cmap[ord(c)] for c in subset} if subset is not None else set(original_bounds)
    warps={}
    for glyph,bounds in original_bounds.items():
        if glyph not in wanted or bounds[2]<=bounds[0] or bounds[3]<=bounds[1]:
            continue
        contours=glyph_segments(source_glyphs,glyph)
        advance=old['hmtx'][glyph][0]
        warp=HorizontalMap(contours,bounds,advance,method,strength)
        font['glyf'][glyph]=transform_outline(contours,warp)
        warps[glyph]=warp
    new_bounds=outline_bounds(font)
    for glyph,warp in warps.items():
        advance=old['hmtx'][glyph][0]
        old_left,_,old_right,_=original_bounds[glyph]
        l,_,r,_=new_bounds[glyph]
        new_advance=0 if advance==0 else round(r-l+(advance-old_right+old_left)*(1-.64*warp.take)*GRID)
        g=font['glyf'][glyph]
        g.recalcBounds(font['glyf'])
        font['hmtx'][glyph]=(new_advance,g.xMin)
    position_anchors(font,warps)
    for key in ('DSIG','FFTM'):
        if key in font:
            del font[key]
    font['head'].fontRevision=1.0
    if subset is None:
        font['hmtx'][cmap[32]]=(round(old['hmtx'][cmap[32]][0]*.947*GRID),0)
        add_kerning(font,old,original_bounds,new_bounds)
    credit(font,method if subset is not None else 'D')
    font.save(path)
    return {name:[x.take,float(x.derivative.min()),float(x.derivative.max())] for name,x in warps.items()}


def main():
    global BASE
    BASE = Path(sys.argv[1])
    strength = float(sys.argv[3]) if len(sys.argv) > 3 else 0.35
    construct("Stems", strength, Path(sys.argv[2]))
    tag = "E" if strength == 0.35 else "D" if strength == 1 else f"{strength:g}"
    font = TTFont(sys.argv[2])
    credit(font, tag)
    font.save(sys.argv[2])


if __name__ == "__main__":
    main()
