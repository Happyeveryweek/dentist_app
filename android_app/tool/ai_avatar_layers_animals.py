"""四个动物角色的分层黏土头像：去背景底图 + 眨眼／眯眼／半张嘴／闭嘴局部图层。
用法：python3 ai_avatar_layers_animals.py （需先用 rembg 生成 <name>_cut.png）。
牙宝见 ai_avatar_layers.py（已定稿，不在此重生成）。"""
from PIL import Image, ImageDraw
import numpy as np, json
from scipy import ndimage as nd

CHARS = {
  # eyes: (x0,x1,y0,y1) 两只眼（含眼线）；mouth: 张嘴＋舌头所在框；颜色：眼线、嘴线
  'dog':    dict(eyes=[(373,459,298,391),(580,666,286,379)], mouth=(462,588,446,524),
                 eye_line=(58,34,18), mouth_line=(92,42,30)),
  'sheep':  dict(eyes=[(374,455,364,452),(575,657,352,443)], mouth=(484,558,476,508),
                 eye_line=(52,36,32), mouth_line=(128,62,60)),
  'dragon': dict(eyes=[(358,447,300,404),(579,670,288,385)], mouth=(452,583,441,501),
                 eye_line=(26,62,50), mouth_line=(86,40,36), eye_margin=20),
  'snake':  dict(eyes=[(352,434,216,321),(567,663,231,338)], mouth=(435,546,386,428),
                 eye_line=(24,62,34), mouth_line=(110,50,44)),
}
S = 512; SS = 4

def inpaint(img, mask, iters=6000, seed=7):
    out = img.copy()
    ys, xs = np.where(mask)
    y0, y1, x0, x1 = ys.min()-3, ys.max()+4, xs.min()-3, xs.max()+4
    p = out[y0:y1, x0:x1]; m = mask[y0:y1, x0:x1]
    ring = nd.binary_dilation(m, iterations=2) & ~m
    p[m] = p[ring].mean(0)
    for _ in range(iters):
        avg = (np.roll(p,1,0)+np.roll(p,-1,0)+np.roll(p,1,1)+np.roll(p,-1,1))/4
        p[m] = avg[m]
    orig = img[y0:y1, x0:x1]
    hf = orig - nd.gaussian_filter(orig, (2,2,0))
    sd = hf[ring].std(0)
    noise = nd.gaussian_filter(np.random.default_rng(seed).normal(0,1,p.shape), (0.7,0.7,0))
    p[m] += (noise/noise[m].std()*sd)[m]
    out[y0:y1, x0:x1] = p
    return out

def strokes(base, paths, color, width):
    H, W = base.shape[:2]
    img = Image.fromarray(base.clip(0,255).astype(np.uint8)).resize((W*SS,H*SS), Image.LANCZOS).convert('RGBA')
    ov = Image.new('RGBA', img.size, (0,0,0,0)); d = ImageDraw.Draw(ov)
    c = tuple(color)+(255,)
    for pts in paths:
        q = [(x*SS, y*SS) for x, y in pts]
        d.line(q, fill=c, width=int(width*SS), joint='curve')
        r = width*SS/2
        for x, y in (q[0], q[-1]): d.ellipse((x-r,y-r,x+r,y+r), fill=c)
    img.alpha_composite(ov)
    return np.asarray(img.resize((W,H), Image.LANCZOS).convert('RGB')).astype(np.float64)

def arc(cx, cy, w, h, up, n=28):
    return [(cx+(-1+2*i/n)*w/2, cy+((-(1-(-1+2*i/n)**2)*h) if up else (1-(-1+2*i/n)**2)*h)) for i in range(n+1)]

def build(name, cfg, outdir, preview):
    src = np.asarray(Image.open(f'{name}_src.png').convert('RGB')).astype(np.float64)
    cut = Image.open(f'{name}_cut.png').convert('RGBA')
    H, W = src.shape[:2]
    yy, xx = np.mgrid[0:H, 0:W]
    pink = src[...,0]-src[...,1]
    # 眼睛：椭圆（含眼线）外扩，避开腮红
    eyemask = np.zeros((H,W), bool); core = np.zeros((H,W), bool); eyes = []
    for x0,x1,y0,y1 in cfg['eyes']:
        cx, cy, rx, ry = (x0+x1)/2, (y0+y1)/2, (x1-x0)/2, (y1-y0)/2
        eyes.append((cx, cy, rx*2))
        e = lambda mx, my: ((xx-cx)/(rx+mx))**2+((yy-cy)/(ry+my))**2 <= 1
        m_ = cfg.get('eye_margin', 12); eyemask |= e(m_, m_); core |= e(5, 5)
    skin_pink = np.median(pink[nd.binary_dilation(eyemask, iterations=6) & ~eyemask])
    blush = nd.binary_opening(pink > skin_pink+22, iterations=2)
    eyemask &= (~blush | core)
    # 嘴：框内的张嘴腔体和舌头（偏红或偏暗），补洞后外扩
    mx0, mx1, my0, my1 = cfg['mouth']
    box = (xx>=mx0-4)&(xx<=mx1+4)&(yy>=my0-4)&(yy<=my1+4)
    lum = src.mean(2)
    skin_lum = np.median(lum[nd.binary_dilation(box, iterations=10) & ~box])
    cav = box & ((pink > skin_pink+30) | (lum < skin_lum-70))
    lab, k = nd.label(cav)
    if k:
        sizes = nd.sum(cav, lab, range(1, k+1)); cav = lab == (np.argmax(sizes)+1)
    cav = nd.binary_fill_holes(nd.binary_closing(cav, iterations=3))
    ys, xs = np.where(cav)
    cx0, cx1, cy0, cy1 = xs.min(), xs.max(), ys.min(), ys.max()
    mouthmask = nd.binary_dilation(cav, iterations=7)
    noeyes = inpaint(src, eyemask); nomouth = inpaint(src, mouthmask)
    el, ml = cfg['eye_line'], cfg['mouth_line']
    closed = strokes(noeyes, [arc(cx, cy+0.12*w, 0.82*w, 0.12*w, False) for cx,cy,w in eyes], el, max(5,0.085*eyes[0][2]))
    happy = strokes(noeyes, [arc(cx, cy+0.06*w, 0.74*w, 0.28*w, True) for cx,cy,w in eyes], el, max(5,0.09*eyes[0][2]))
    mw = cx1-cx0
    # 闭嘴：沿张嘴上沿画一道微笑
    top = cy0 + 0.25*(cy1-cy0)
    mclosed = strokes(nomouth, [arc((cx0+cx1)/2, top, 0.8*mw, 0.16*mw, False)], ml, max(5,0.075*mw))
    # 半张：原嘴竖向压到 55%，上沿不动
    mh = nomouth.copy()
    hh = cy1-cy0+1; nh = max(3, int(hh*0.55))
    region = src[cy0:cy1+1, cx0:cx1+1].astype(np.uint8)
    sq = np.asarray(Image.fromarray(region).resize((cx1-cx0+1, nh), Image.LANCZOS)).astype(np.float64)
    msq = np.asarray(Image.fromarray((cav[cy0:cy1+1, cx0:cx1+1]*255).astype(np.uint8)).resize((cx1-cx0+1, nh), Image.LANCZOS)).astype(np.float64)/255
    msq = nd.gaussian_filter(msq, 0.8)[...,None]
    reg = mh[cy0:cy0+nh, cx0:cx1+1]; mh[cy0:cy0+nh, cx0:cx1+1] = reg*(1-msq)+sq*msq
    variants = {'eyes_closed':(closed,eyemask),'eyes_happy':(happy,eyemask),'mouth_closed':(mclosed,mouthmask),'mouth_half':(mh,mouthmask)}
    bx0, by0, bx1, by1 = cut.getbbox()
    side = int(max(bx1-bx0, by1-by0)*1.08)
    cxm, cym = (bx0+bx1)//2, (by0+by1)//2
    crop = (cxm-side//2, cym-side//2, cxm-side//2+side, cym-side//2+side)
    to512 = lambda im: im.crop(crop).resize((S,S), Image.LANCZOS)
    base = to512(cut)
    base.save(f'{outdir}/ai_clay_{name}.webp', 'WEBP', quality=92, method=6)
    meta = {}; full = {}
    for k_, (img, mask) in variants.items():
        f = np.clip(nd.distance_transform_edt(nd.binary_dilation(mask, iterations=2))/10, 0, 1)
        f = f*f*(3-2*f)
        L = to512(Image.fromarray(np.dstack([img.clip(0,255), f*255]).astype(np.uint8), 'RGBA'))
        full[k_] = L
        bb = L.getbbox(); bb = (bb[0]-1, bb[1]-1, bb[2]+1, bb[3]+1)
        L.crop(bb).save(f'{outdir}/ai_clay_{name}_{k_}.webp', 'WEBP', lossless=True, method=6)
        meta[k_] = [bb[0]/S, bb[1]/S, (bb[2]-bb[0])/S, (bb[3]-bb[1])/S]
    base.save(f'{preview}/{name}_base.png')
    for k_, L in full.items(): L.save(f'{preview}/{name}_{k_}_full.png')
    return meta

if __name__ == '__main__':
    import os, sys
    out = sys.argv[1] if len(sys.argv) > 1 else 'assets'
    pre = sys.argv[2] if len(sys.argv) > 2 else 'preview'
    os.makedirs(out, exist_ok=True); os.makedirs(pre, exist_ok=True)
    allmeta = {n: build(n, c, out, pre) for n, c in CHARS.items()}
    json.dump(allmeta, open(f'{pre}/meta.json', 'w'), indent=1)
    print(json.dumps(allmeta))
