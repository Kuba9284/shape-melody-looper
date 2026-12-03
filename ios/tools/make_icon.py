# Cavebeat icon v2 (original art): a neon light-trail that zig-zags up the icon, bouncing at colored pegs, ending in a glowing cube.
# usage: python3 make_icon.py icon-1024.png logo-512.png   (needs Pillow)
from PIL import Image, ImageDraw, ImageFilter, ImageChops
import math, random, sys
S = 1024
random.seed(11)

def layer(): return Image.new("RGBA", (S, S), (0, 0, 0, 0))
def add(base, top):
    t = top.convert("RGBA"); a = t.split()[3]
    rgb = Image.composite(Image.merge("RGB", t.split()[:3]), Image.new("RGB", (S, S), (0, 0, 0)), a)
    return ImageChops.add(base.convert("RGB"), rgb).convert("RGBA")
def lerp(a, b, k): return tuple(int(a[i] + (b[i] - a[i]) * k) for i in range(3))

# background: near-black violet with a soft radial lift and a faint grid
bg = Image.new("RGB", (S, S))
px = bg.load()
for y in range(S):
    for x in range(S):
        d = math.hypot(x - 380, y - 760) / 900
        px[x, y] = lerp((46, 22, 110), (6, 4, 20), min(1, d))
img = bg.convert("RGBA")
g = layer(); gd = ImageDraw.Draw(g)
for v in range(0, S, 64):
    gd.line([(v, 0), (v, S)], fill=(255, 255, 255, 9), width=2); gd.line([(0, v), (S, v)], fill=(255, 255, 255, 9), width=2)
img = Image.alpha_composite(img, g)

# the path: 45-degree zig-zag, bouncing off pegs (x, y)
pts = [(190, 850), (470, 570), (330, 430), (610, 150)]
pts = [(200, 860), (520, 540), (380, 400), (640, 140)]
cols = [(60, 220, 255), (255, 80, 200), (255, 229, 59)]

def trail(width, k0=0.0):
    l = layer(); d = ImageDraw.Draw(l)
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        steps = 60
        for s in range(steps):
            u = s / steps; v = (s + 1) / steps
            c = lerp(cols[min(i, 2)], cols[min(i + 1, 2)], u)
            d.line([(a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u), (a[0] + (b[0] - a[0]) * v, a[1] + (b[1] - a[1]) * v)], fill=c + (255,), width=width)
    for p in pts[1:-1]:
        d.ellipse([p[0] - width / 2, p[1] - width / 2, p[0] + width / 2, p[1] + width / 2], fill=cols[1] + (255,))
    return l

wide = trail(46); core = trail(16)
img = add(img, wide.filter(ImageFilter.GaussianBlur(42)))
img = add(img, wide.filter(ImageFilter.GaussianBlur(16)))
img = Image.alpha_composite(img, trail(26).point(lambda v: v) if False else trail(22))
img = Image.alpha_composite(img, core.point(lambda v: v) if False else Image.merge("RGBA", [Image.new("L", (S, S), 255)] * 3 + [core.split()[3].point(lambda v: v // 2)]))

# pegs at the two bounce points (small rectangles, as in the game)
pegs = [((505, 520, 565, 560), (255, 80, 200)), ((335, 395, 395, 435), (60, 220, 255))]
pl = layer(); pd = ImageDraw.Draw(pl)
# peg beyond the cube face: bounce 1 at (520,540) flips x -> peg on the right; bounce 2 at (380,400) flips y -> peg on the left
pegs = [((548, 500, 576, 580), (255, 120, 220)), ((340, 360, 420, 388), (110, 235, 255))]
for r, c in pegs: pd.rectangle(r, fill=c + (255,))
img = add(img, pl.filter(ImageFilter.GaussianBlur(24))); img = add(img, pl.filter(ImageFilter.GaussianBlur(10)))
img = Image.alpha_composite(img, pl)

# sparks at the bounce points
sp = layer(); sd = ImageDraw.Draw(sp)
for (cx, cy, ang0, col) in [(572, 540, -0.9, (255, 150, 230)), (380, 374, -2.3, (140, 240, 255))]:
    for _ in range(26):
        a = ang0 + random.uniform(-0.9, 0.9); dist = random.uniform(30, 170)
        x, y = cx + math.cos(a) * dist, cy + math.sin(a) * dist; z = random.uniform(4, 11)
        sd.rectangle([x - z / 2, y - z / 2, x + z / 2, y + z / 2], fill=col + (int(255 * (1 - dist / 200)),))
img = add(img, sp.filter(ImageFilter.GaussianBlur(8))); img = Image.alpha_composite(img, sp)

# the cube at the end of the trail: yellow, translucent fill, hot white core line
cx, cy, h = 680, 190, 112
cl = layer(); cd = ImageDraw.Draw(cl)
cd.rectangle([cx - h, cy - h, cx + h, cy + h], outline=(255, 229, 59, 255), width=28)
for blur, n in [(70, 2), (26, 1)]:
    for _ in range(n): img = add(img, cl.filter(ImageFilter.GaussianBlur(blur)))
fl = layer(); ImageDraw.Draw(fl).rectangle([cx - h, cy - h, cx + h, cy + h], fill=(255, 229, 59, 60))
img = Image.alpha_composite(img, fl); img = Image.alpha_composite(img, cl)
co = layer(); ImageDraw.Draw(co).rectangle([cx - h + 6, cy - h + 6, cx + h - 6, cy + h - 6], outline=(255, 252, 215, 255), width=8)
img = Image.alpha_composite(img, co)

out = img.convert("RGB")
out.save(sys.argv[1]); out.resize((512, 512), Image.LANCZOS).save(sys.argv[2])
print("ok")
