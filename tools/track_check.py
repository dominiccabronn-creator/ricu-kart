"""Validates track centerlines the same way the game samples them (uniform Catmull-Rom, ~1 m spacing).
Reports length, minimum separation between distant parts of the lap (ignoring pairs >= 7 m apart in height,
i.e. bridges over roads), the sharpest turn, and the steepest slope.  Optionally renders a top-down PNG."""
import math, sys, json
from PIL import Image, ImageDraw

def cr(p0, p1, p2, p3, t):
    t2, t3 = t * t, t * t * t
    return tuple(0.5 * ((2 * p1[k]) + (-p0[k] + p2[k]) * t + (2 * p0[k] - 5 * p1[k] + 4 * p2[k] - p3[k]) * t2 + (-p0[k] + 3 * p1[k] - 3 * p2[k] + p3[k]) * t3) for k in range(3))

def sample(pts):
    m = len(pts)
    dense = []
    for i in range(m):
        p0, p1, p2, p3 = pts[(i - 1) % m], pts[i], pts[(i + 1) % m], pts[(i + 2) % m]
        for k in range(60):
            dense.append(cr(p0, p1, p2, p3, k / 60))
    cum = [0.0]
    for i in range(len(dense)):
        a, b = dense[i], dense[(i + 1) % len(dense)]
        cum.append(cum[-1] + math.hypot(b[0] - a[0], b[2] - a[2]))
    L = cum[-1]
    N = int(L)
    seg = L / N
    out = []
    j = 0
    for i in range(N):
        d = i * seg
        while j < len(dense) - 1 and cum[j + 1] < d:
            j += 1
        a, b = dense[j], dense[(j + 1) % len(dense)]
        sl = cum[j + 1] - cum[j]
        f = (d - cum[j]) / sl if sl > 1e-4 else 0
        out.append(tuple(a[k] + (b[k] - a[k]) * f for k in range(3)))
    return out, seg

def check(name, pts, width, draw=None):
    s, seg = sample(pts)
    N = len(s)
    best = (1e9, None)
    for i in range(0, N, 2):
        for j in range(i + 1, N, 2):
            d = min(j - i, N - (j - i)) * seg
            if d < 60:
                continue
            if abs(s[i][1] - s[j][1]) >= 7.0:
                continue
            v = math.hypot(s[i][0] - s[j][0], s[i][2] - s[j][2])
            if v < best[0]:
                best = (v, (i / N, j / N))
    hd = [math.atan2(s[(i + 1) % N][0] - s[i - 1][0], s[(i + 1) % N][2] - s[i - 1][2]) for i in range(N)]
    turn = 0
    for i in range(N):
        dd = (hd[(i + 10) % N] - hd[i] + math.pi) % (2 * math.pi) - math.pi
        turn = max(turn, abs(dd))
    slope = max(abs(s[(i + 3) % N][1] - s[i - 3][1]) / (6 * seg) for i in range(N))
    ok = best[0] > width + 8
    print(f"{name:24s} len {N*seg:6.0f} m  min-sep {best[0]:5.1f} m at {best[1]}  sharpest {math.degrees(turn):4.0f}°/10m  slope {slope*100:4.1f}%  {'OK' if ok else 'TOO CLOSE'}")
    if draw:
        xs = [p[0] for p in s]; zs = [p[2] for p in s]
        mn, mx = min(min(xs), min(zs)) - 20, max(max(xs), max(zs)) + 20
        sc = 600 / (mx - mn)
        im = Image.new('RGB', (620, 620), (30, 40, 50)); d = ImageDraw.Draw(im)
        for i in range(N):
            a, b = s[i], s[(i + 1) % N]
            h = int(min(255, 60 + a[1] * 14))
            d.line([((a[0] - mn) * sc + 10, (a[2] - mn) * sc + 10), ((b[0] - mn) * sc + 10, (b[2] - mn) * sc + 10)], fill=(h, 200, 255 - h), width=max(2, int(width * sc)))
        for f in [0, 0.25, 0.5, 0.75]:
            p = s[int(f * N)]
            d.text(((p[0] - mn) * sc + 14, (p[2] - mn) * sc + 4), str(f), fill=(255, 255, 0))
        im.save(draw)
    return ok

if __name__ == '__main__':
    tracks = json.load(open(sys.argv[1]))
    for t in tracks:
        check(t['name'], t['pts'], t['width'], t.get('draw'))
