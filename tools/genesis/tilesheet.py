#!/usr/bin/env python3
"""Render a Mega Drive ROM as raw 4bpp 8x8 tiles, one PNG per 64KB chunk."""
import sys, numpy as np
from PIL import Image

rom = open(sys.argv[1], 'rb').read()
out = sys.argv[2]
CHUNK = 0x10000
W = 32  # tiles across
pal = np.array([[i * 17, i * 17, i * 17] for i in range(16)], np.uint8)

for base in range(0, len(rom), CHUNK):
    b = np.frombuffer(rom[base:base + CHUNK], np.uint8)
    n = len(b) // 32
    t = b[:n * 32].reshape(n, 8, 4)
    px = np.empty((n, 8, 8), np.uint8)
    px[:, :, 0::2] = t >> 4
    px[:, :, 1::2] = t & 15
    H = n // W
    img = px[:H * W].reshape(H, W, 8, 8).transpose(0, 2, 1, 3).reshape(H * 8, W * 8)
    Image.fromarray(pal[img]).resize((W * 16, H * 16), Image.NEAREST).save(
        f"{out}/raw_{base:06X}.png")
print("done")
