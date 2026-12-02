# Original icon: a glowing cube in a stair-stepped cave (the app's own visual language), pegs and sparks.
from PIL import Image, ImageDraw, ImageFilter, ImageChops
import random, sys
S=1024; SS=1
random.seed(7)

def layer(): return Image.new("RGBA",(S,S),(0,0,0,0))
def add(base, top):   # additive composite
    b=base.convert("RGB"); t=top.convert("RGBA")
    a=t.split()[3]
    tr=Image.merge("RGB",t.split()[:3])
    tr=Image.composite(tr, Image.new("RGB",(S,S),(0,0,0)), a)
    return ImageChops.add(b,tr).convert("RGBA")

# wall: deep blue vertical gradient with a faint brick texture
bg=Image.new("RGB",(S,S))
px=bg.load()
for y in range(S):
    k=y/(S-1)
    c=(int(10+ (6-10)*k), int(52+(18-52)*k), int(210+(70-210)*k))
    for x in range(S): px[x,y]=c
wall=bg.convert("RGBA")
bl=layer(); d=ImageDraw.Draw(bl)
for row in range(0,S,64):
    off=32 if (row//64)%2 else 0
    for col in range(-64,S,128):
        d.rectangle([col+off+4,row+4,col+off+124,row+60],fill=(255,255,255,9))
wall=Image.alpha_composite(wall,bl)
# vignette
vig=Image.new("L",(S,S),0); vd=ImageDraw.Draw(vig); vd.ellipse([-200,-200,S+200,S+200],fill=255)
vig=vig.filter(ImageFilter.GaussianBlur(160))
dark=Image.new("RGBA",(S,S),(0,0,10,255))
wall=Image.composite(wall,dark,vig.point(lambda v:int(110+v*0.57)))

# cave: three overlapping rectangles stepping up and to the right (bounding boxes of the cube's flights)
caves=[(120,590,560,930),(330,330,700,690),(520,110,910,470)]
mask=Image.new("L",(S,S),0); md=ImageDraw.Draw(mask)
for r in caves: md.rectangle(r,fill=255)
def band(px):
    return ImageChops.subtract(mask.filter(ImageFilter.MaxFilter(px)),mask)
def tint(m,col,a=255):
    l=Image.new("RGBA",(S,S),col+(0,)); l.putalpha(m.point(lambda v:v*a//255)); return l
edge=tint(band(27),(70,130,255))
glow=edge.filter(ImageFilter.GaussianBlur(34))
glow2=edge.filter(ImageFilter.GaussianBlur(12))
img=add(wall,glow); img=add(img,glow2)
cave=tint(mask,(2,3,10)); 
img=Image.alpha_composite(img,cave)
img=Image.alpha_composite(img,tint(band(9),(150,200,255),235))
# floor grid hint inside caves
gr=layer(); gd=ImageDraw.Draw(gr)
for r in caves:
    for x in range(r[0]+40,r[2],80): gd.line([(x,r[1]),(x,r[3])],fill=(255,255,255,12),width=2)
    for y in range(r[1]+40,r[3],80): gd.line([(r[0],y),(r[2],y)],fill=(255,255,255,12),width=2)
gr.putalpha(ImageChops.multiply(gr.split()[3],mask))
img=Image.alpha_composite(img,gr)

# pegs: coloured bars outside the cave edges, where the cube bounced
pegs=[((690,640,735,770),(255,95,210)),     # pink, right of the middle cave
      ((200,880,330,925),(95,255,140)),       # green, below the lower cave
      ((880,250,925,380),(124,249,255)),      # cyan, right of the top cave
      ((380,285,520,330),(255,154,46))]       # orange, above the middle cave
pl=layer(); pd=ImageDraw.Draw(pl)
for r,c in pegs: pd.rectangle(r,fill=c+(255,))
img=add(img,pl.filter(ImageFilter.GaussianBlur(26))); img=add(img,pl.filter(ImageFilter.GaussianBlur(26)))
img=Image.alpha_composite(img,pl)
hl=layer(); hd=ImageDraw.Draw(hl)
for r,c in pegs: hd.rectangle((r[0]+6,r[1]+6,r[2]-6,r[3]-6),fill=tuple(min(255,v+70) for v in c)+(180,))
img=Image.alpha_composite(img,hl)

# sparks flying off the pink peg
sp=layer(); sd=ImageDraw.Draw(sp)
for i in range(46):
    ang=random.uniform(-2.4,-0.5)
    import math
    dist=random.uniform(40,230)
    cx=735+math.cos(ang)*dist*-1.0*-1; cy=700+math.sin(ang)*dist
    sz=random.uniform(5,15)
    a=int(255*(1-dist/260))
    col=random.choice([(255,95,210),(255,200,240),(255,255,255)])
    sd.rectangle([cx-sz/2,cy-sz/2,cx+sz/2,cy+sz/2],fill=col+(max(60,a),))
img=add(img,sp.filter(ImageFilter.GaussianBlur(10))); img=Image.alpha_composite(img,sp)

# the cube: yellow outline with a soft fill and a strong glow
cx,cy,half=515,510,108
cl=layer(); cd2=ImageDraw.Draw(cl)
cd2.rectangle([cx-half,cy-half,cx+half,cy+half],outline=(255,229,59,255),width=30)
img=add(img,cl.filter(ImageFilter.GaussianBlur(60)))
img=add(img,cl.filter(ImageFilter.GaussianBlur(60)))
img=add(img,cl.filter(ImageFilter.GaussianBlur(22)))
fill=layer(); fd=ImageDraw.Draw(fill)
fd.rectangle([cx-half,cy-half,cx+half,cy+half],fill=(255,229,59,70))
img=Image.alpha_composite(img,fill)
img=Image.alpha_composite(img,cl)
core=layer(); kd=ImageDraw.Draw(core)
kd.rectangle([cx-half+5,cy-half+5,cx+half-5,cy+half-5],outline=(255,250,200,255),width=8)
img=Image.alpha_composite(img,core)

out=img.convert("RGB")
out.save(sys.argv[1]); out.resize((512,512),Image.LANCZOS).save(sys.argv[2])
print("ok")
