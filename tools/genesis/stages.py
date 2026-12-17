import sys, struct, numpy as np
from PIL import Image, ImageDraw
import os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); from lzss import lzss
d = open(sys.argv[1], 'rb').read(); out = sys.argv[2]
a = 0x11020; res = {}
while True:
    i, p, x = struct.unpack('>HIH', d[a:a + 8])
    if i == 0: break
    res[i] = (p, x); a += 8
def pal(rid):
    p = res[rid][0]; c = [struct.unpack('>H', d[p + 2*k:p + 2*k + 2])[0] for k in range(16)]
    return np.array([(((v >> 1) & 7) * 36, ((v >> 5) & 7) * 36, ((v >> 9) & 7) * 36) for v in c], np.uint8)
def render(o, P):
    w, h, nt = struct.unpack('>HHH', o[:6])
    tb = np.frombuffer(o[8:8 + nt*32], np.uint8)
    m = np.frombuffer(o[8 + nt*32:8 + nt*32 + w*h*2], '>u2').reshape(h, w)
    T = np.zeros((len(tb)//32, 8, 8), np.uint8)
    T[:, :, 0::2] = (tb[:len(T)*32] >> 4).reshape(-1, 8, 4); T[:, :, 1::2] = (tb[:len(T)*32] & 15).reshape(-1, 8, 4)
    img = np.zeros((h*8, w*8), np.uint8)
    for y in range(h):
        for x in range(w):
            e = int(m[y, x]); t = e & 0x7FF
            if t >= len(T): continue
            b = T[t]
            if e & 0x800: b = b[:, ::-1]
            if e & 0x1000: b = b[::-1, :]
            img[y*8:y*8+8, x*8:x*8+8] = b
    return P[img], (w, h, nt)
ids = [0x1001,0x1002,0x1003,0x1004,0x1005,0x1006,0x1007,0x1008,0x1009,0x100A,0x100B,0x100C,0x100D,0x100E,0x100F]
ims = []
for rid in ids:
    o = lzss(d, *res[rid]); im, info = render(o, pal(rid + 0x20)); ims.append((rid, im, info))
W = max(i.shape[1] for _, i, _ in ims); H = sum(i.shape[0] + 14 for _, i, _ in ims)
sheet = Image.new('RGB', (W, H), (0, 0, 0)); dr = ImageDraw.Draw(sheet); y = 0
for rid, im, info in ims:
    dr.text((2, y), f"{rid:04X}  {info[0]}x{info[1]} cells, {info[2]} tiles", fill=(255, 255, 0)); y += 12
    sheet.paste(Image.fromarray(im), (0, y)); y += im.shape[0] + 2
sheet.save(out); print(sheet.size)
