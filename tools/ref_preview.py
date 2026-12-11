"""Full-screen reference frames for a stage (PC preview of milestone 2)."""
import sys
from PIL import Image
import pack, next_render
from arcade_road import ArcadeRoad

if __name__ == "__main__":
    pages, levels, r0, r1 = pack.all_pages(sys.argv[1])
    st = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    win = pages[40] + pages[41]
    cols = pages[42] + pages[43]
    runs = pages[44] + pages[45]
    info = pages[46 + st * 3]
    pal = next_render.palette_from_info(info)
    rd = ArcadeRoad(win, cols, levels[st])
    rd.speed = 250
    shots = []
    for t in range(1, 1440):
        rd.car_x = -(rd.road_width >> 16)          # stay centred on road 1
        rd.tick()
        if t % 120 == 0:
            shots.append(next_render.to_image(next_render.render_indices(rd, runs), pal))
    sheet = Image.new("RGB", (320 * 4, 256 * 3))
    for k, im in enumerate(shots[:12]):
        sheet.paste(im, ((k % 4) * 320, (k // 4) * 256))
    sheet.save(f"../build/ref_stage{st + 1:02d}.png")
