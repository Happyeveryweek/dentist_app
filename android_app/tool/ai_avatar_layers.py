from PIL import Image, ImageDraw
import numpy as np, json
from scipy import ndimage as nd
src=np.asarray(Image.open('tooth_src.png').convert('RGB')).astype(np.float64)
cut=Image.open('tooth_cut.png').convert('RGBA')
H,W=src.shape[:2]
yy,xx=np.mgrid[0:H,0:W]
def ellipse(cx,cy,rx,ry): return ((xx-cx)/rx)**2+((yy-cy)/ry)**2<=1
def inpaint(img,mask,iters=6000):
    out=img.copy()
    ys,xs=np.where(mask); y0,y1,x0,x1=ys.min()-2,ys.max()+3,xs.min()-2,xs.max()+3
    p=out[y0:y1,x0:x1]; m=mask[y0:y1,x0:x1]
    # init with boundary mean
    ring=nd.binary_dilation(m,iterations=2)&~m
    p[m]=p[ring].mean(0)
    for _ in range(iters):
        avg=(np.roll(p,1,0)+np.roll(p,-1,0)+np.roll(p,1,1)+np.roll(p,-1,1))/4
        p[m]=avg[m]
    # 补上与周围一致的细微纹理，避免平滑补丁显出边框
    orig=img[y0:y1,x0:x1]
    hf=orig-nd.gaussian_filter(orig,(2,2,0))
    sd=hf[ring].std(0)
    rng=np.random.default_rng(7)
    noise=nd.gaussian_filter(rng.normal(0,1,p.shape),(0.7,0.7,0))
    noise=noise/noise[m].std()*sd
    p[m]+=noise[m]
    out[y0:y1,x0:x1]=p
    return out
EYES=[(428.5,410.5),(624,408.5)]; RX,RY=37.5+15,43.5+14
MOUTH=(528,481.5,40+8,28.5+8)
pink=(src[...,0]-src[...,1])
blush=nd.binary_opening(pink>22,iterations=2)
eyecore=ellipse(*EYES[0],37.5+7,43.5+7)|ellipse(*EYES[1],37.5+7,43.5+7)
eyemask=(ellipse(*EYES[0],RX,RY)|ellipse(*EYES[1],RX,RY))&(~blush|eyecore)
mouthmask=(np.abs((xx-528)/62)**4+np.abs((yy-482)/46)**4)<=1
noeyes=inpaint(src,eyemask)
nomouth=inpaint(src,mouthmask)
SS=4
def strokes(base, paths, color, width):
    # paths: list of point lists in src coords; antialiased via supersample
    img=Image.fromarray(base.clip(0,255).astype(np.uint8))
    big=img.resize((W*SS,H*SS),Image.LANCZOS)
    ov=Image.new('RGBA',big.size,(0,0,0,0)); d=ImageDraw.Draw(ov)
    for pts in paths:
        q=[(x*SS,y*SS) for x,y in pts]
        d.line(q,fill=color,width=int(width*SS),joint='curve')
        r=width*SS/2
        for x,y in (q[0],q[-1]): d.ellipse((x-r,y-r,x+r,y+r),fill=color)
    big=big.convert('RGBA'); big.alpha_composite(ov)
    return np.asarray(big.resize((W,H),Image.LANCZOS).convert('RGB')).astype(np.float64)
def arc(cx,cy,w,h,up,n=24):
    pts=[]
    for i in range(n+1):
        t=-1+2*i/n; x=cx+t*w/2; y=cy+(-(1-t*t)*h if up else (1-t*t)*h)
        pts.append((x,y))
    return pts
NAVY=(22,38,72,255)
closed=strokes(noeyes,[arc(cx,cy+12,64,10,False) for cx,cy in EYES],NAVY,7)
happy=strokes(noeyes,[arc(cx,cy+6,58,22,True) for cx,cy in EYES],NAVY,7.5)
MOUTHC=(110,36,40,255)
mclosed=strokes(nomouth,[arc(528,472,58,13,False)],MOUTHC,7.5)
# half-open: original mouth squashed vertically to 55% anchored at top
mh=nomouth.copy()
mx0,mx1,my0,my1=486,571,451,512
orig=Image.fromarray(src[my0:my1,mx0:mx1].astype(np.uint8))

nh=int((my1-my0)*0.6)
sq=np.asarray(orig.resize((mx1-mx0,nh),Image.LANCZOS)).astype(np.float64)
lum=sq.mean(2); sat=sq.max(2)-sq.min(2); inside=((lum<215)|(sat>40)).astype(float)
inside=nd.gaussian_filter(inside,0.8)[...,None]
reg=mh[my0:my0+nh,mx0:mx1]; mh[my0:my0+nh,mx0:mx1]=reg*(1-inside)+sq*inside
variants={'eyes_closed':(closed,eyemask),'eyes_happy':(happy,eyemask),'mouth_closed':(mclosed,mouthmask),'mouth_half':(mh,mouthmask)}
# common crop -> 512
CROP=(87,55,947,915); S=512
def to512(rgba): return rgba.crop(CROP).resize((S,S),Image.LANCZOS)
base=to512(cut); base.save('out/tooth_base.png')
alpha_base=np.asarray(base)[...,3]
meta={}
full={}
for name,(img,mask) in variants.items():
    feather=np.clip(nd.distance_transform_edt(nd.binary_dilation(mask,iterations=2))/10,0,1)
    feather=feather*feather*(3-2*feather)
    rgba=np.dstack([img.clip(0,255),feather*255]).astype(np.uint8)
    L=to512(Image.fromarray(rgba,'RGBA'))
    full[name]=L
    bb=L.getbbox(); bb=(bb[0]-1,bb[1]-1,bb[2]+1,bb[3]+1)
    L.crop(bb).save(f'out/tooth_{name}.png')
    meta[name]=[bb[0]/S,bb[1]/S,(bb[2]-bb[0])/S,(bb[3]-bb[1])/S]
json.dump(meta,open('out/meta.json','w'),indent=1)
# preview frames composite (exact as Flutter: base + patch at rect)
def comp(*names):
    f=base.copy()
    for n in names: f.alpha_composite(full[n])
    return f
frames=[('睁眼',comp()),('眨眼',comp('eyes_closed')),('开心眯眼',comp('eyes_happy')),('说话-半张',comp('mouth_half')),('说话-闭嘴',comp('mouth_closed'))]
sheet=Image.new('RGBA',(S*5,S),(244,246,250,255))
for i,(_,f) in enumerate(frames): sheet.alpha_composite(f,(i*S,0))
sheet.save('/workspace/avatar_preview/tooth_frames.png')
for n,(_,f) in zip(['open','blink','squint','mouth_half','mouth_closed'],frames):
    bg=Image.new('RGBA',(S,S),(244,246,250,255)); bg.alpha_composite(f); bg.save(f'/workspace/avatar_preview/tooth_{n}.png')
print(meta)
