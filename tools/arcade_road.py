"""Python port of OutRun's road generator, following CannonBall's oroad.cpp
(Copyright Chris White, see LICENSE-CANNONBALL.txt), driven by data from the
user's own ROM set.

Each tick produces, for every screen line of the 320x224 arcade display:
  sel[y]        road ROM line (0..511) or None for sky
plus per-sel tables:
  h0[sel], h1[sel]   horizontal scroll of road 0 / road 1
and the colour bits come from the ROM's per-line colour table at pos_fine.
"""
import math

ROAD_BGCOLOR = 0x109EE
ROAD_END = 0x79C
CAR_BASE_INC = 0x12F


def isqrt(n):
    return math.isqrt(n) if n > 0 else 0


def s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def s32(v):
    v &= 0xFFFFFFFF
    return v - 0x100000000 if v & 0x80000000 else v


def cdiv(a, b):
    """C-style integer division (truncate toward zero)."""
    q = abs(a) // abs(b)
    return q if (a >= 0) == (b >= 0) else -q


class ArcadeRoad:
    def __init__(self, hm_window, colour_bytes, lvl):
        """hm_window: 16K height window as the Next maps it at 0xC000 (pack.height_pages);
        colour_bytes: packed colour table (pack.colour_pages, 16K)."""
        self.win = hm_window
        self.colours = colour_bytes
        self.lvl = lvl
        self.path = lvl["path_bytes"]                   # raw CPU1 path bytes for the stage
        self.road_y = [0] * 0x1000
        self.road_x = [0] * 0x200
        self.road_unk = [0] * 0x200
        self.road0_h = [0] * 0x200
        self.road1_h = [0] * 0x200
        self.road_p0, self.road_p1, self.road_p2, self.road_p3 = 0, 0x400, 0x800, 0xC00
        self.road_pos = 0
        self.road_pos_old = 0
        self.road_pos_change = 0
        self.pos_fine = self.pos_fine_old = self.pos_fine_diff = 0
        self.granular_rem = 0
        self.horizon_set = 0
        self.horizon_base = 0
        self.horizon_offset = 0
        self.height_ctrl = 0
        self.height_lookup = 0
        self.height_lookup_wrk = 0
        self.height_index = self.height_inc = self.height_step = 0
        self.height_start = self.height_end = 0
        self.height_ctrl2 = 0
        self.height_addr = 0
        self.elevation = 0
        self.height_delay = 0
        self.step_adjust = 1
        self.do_height_inc = 0
        self.up_mult = self.down_mult = 1
        self.horizon_mod = 0
        self.height_final = 0
        self.change_per_entry = 0
        self.d5_o = 0
        self.a3_o = 0
        self.y_addr = 0
        self.scanline = 0
        self.total_height = 0
        self.length_offset = 0
        self.section_lengths = [0] * 7
        self.counter = 0
        self.a1_lookup = 0
        self.horizon_y2 = 0
        # width / car
        self.wh_offset = 0
        self.road_width = (0x1C2 << 16) if lvl["index"] == 0 else 0
        self.road_width_next = 0
        self.road_width_adj = 0
        self.change_width = 0
        self.car_x = -(self.road_width >> 16)
        self.speed = 0                                   # car_increment >> 16 (km/h)
        self.first = True

    # ---------------------------------------------------------------- helpers
    def read_path(self, addr):
        b = self.path
        return s16((b[addr] << 8) | b[addr + 1]) if addr + 1 < len(b) else 0

    def hm8(self, a):
        return self.win[a - 0xC000]

    def hm16(self, a):
        return s16((self.win[a - 0xC000] << 8) | self.win[a - 0xC000 + 1])

    # -------------------------------------------------------------- per tick
    def tick(self):
        self.move()
        self.pipeline()

    def pipeline(self):
        self.rotate_values()
        self.setup_road_x()
        self.setup_road_y()
        self.set_road_y()
        self.set_horizon_y()
        self.do_road_data()

    def move(self):
        # position update (oferrari.update_road_pos without the bend factor)
        car_inc = CAR_BASE_INC * self.speed
        self.road_pos += car_inc
        # set_granular_position: three calls a 30 Hz tick (the tick and two 60 Hz vints)
        for _ in range(3):
            result, rem = divmod(self.speed, 0x40)
            self.granular_rem += rem
            if self.granular_rem >= 0x40:
                self.granular_rem -= 0x40
                result += 1
            self.pos_fine = (self.pos_fine + result) & 0xFFFF
        self.update_road()

    def rotate_values(self):
        p0 = self.road_p0
        self.road_p0, self.road_p1, self.road_p2, self.road_p3 = self.road_p1, self.road_p2, self.road_p3, p0
        self.road_pos_change = (self.road_pos >> 16) - self.road_pos_old
        self.road_pos_old = self.road_pos >> 16

    # ------------------------------------------------- width / height lookup
    def update_road(self):
        wh = self.lvl["width_height"]
        if self.wh_offset < len(wh):
            p, flag, v, chg = wh[self.wh_offset]
            if p <= (self.road_pos >> 16):
                if flag == 0:
                    if self.height_lookup == 0:
                        self.height_lookup = v
                else:
                    width, change = v, chg
                    cur = s16(self.road_width >> 16)
                    if width != cur:
                        if width <= cur:
                            change = -change
                        self.road_width_next = width
                        self.road_width_adj = change
                        self.change_width = -1
                self.wh_offset += 1
        if self.change_width and self.speed:
            d0 = (self.speed * self.road_width_adj) << 4
            self.road_width += d0
            if d0 > 0:
                if self.road_width_next < s16(self.road_width >> 16):
                    self.change_width = 0
                    self.road_width = self.road_width_next << 16
            else:
                if self.road_width_next >= s16(self.road_width >> 16):
                    self.change_width = 0
                    self.road_width = self.road_width_next << 16

    # ------------------------------------------------------------- road x
    def setup_road_x(self):
        if self.road_pos_change != 0 or self.first:
            self.first = False
            addr = (self.road_pos >> 16) << 2
            self.setup_x_data(addr)
        self.setup_hscroll()

    def setup_x_data(self, addr):
        rp = self.read_path
        x = s16(rp(addr) + rp(addr + 4))
        y = s16(rp(addr + 2) + rp(addr + 6))
        distance = isqrt(x * x + y * y) or 1
        cxd = s16(cdiv(x << 14, distance))
        cyd = s16(cdiv(y << 14, distance))
        rx = self.road_x
        for i in range(0x80):
            rx[i] = 0x3210
        cxt = cyt = 0
        cstart = 0
        cinc_old = 0
        scan = 0x37E // 2
        for _ in range(0x21):
            xn = rp(addr) + rp(addr + 4)
            yn = rp(addr + 2) + rp(addr + 6)
            addr += 8
            cxt += xn
            cyt += yn
            d0 = ((cxt >> 5) * cyd) - ((cyt >> 5) * cxd)
            d2 = ((cxt >> 5) * cxd) + ((cyt >> 5) * cyd)
            d0, d2 = s32(d0), s32(d2)
            d2 >>= 7
            d1 = (d2 >> 7) + 0x410
            cinc = s16(cdiv(d0, d1))
            cend = s16(cdiv(d2, d1) * 4)
            steps = cend - cstart
            if steps < 0:
                return
            if steps == 0:
                continue
            xinc = cdiv(cinc - cinc_old, steps)
            xv = cinc_old
            for _p in range(cstart, cend + 1):
                xv = s16(xv + xinc)
                if xv < -0x3200 or xv > 0x3200:
                    return
                rx[scan] = xv
                scan -= 1
                if scan < 0:
                    return
            cinc_old = cinc
            cstart = cend

    def setup_hscroll(self):
        w = s16(self.road_width >> 16)
        self.do_road_offset(self.road0_h, -w)
        self.do_road_offset(self.road1_h, +w)

    def do_road_offset(self, dst, width):
        car_offset = self.car_x + width
        inc = 0
        rx = self.road_x
        if car_offset != 0:
            car_offset <<= 7
            for i in range(0x200):
                h = inc >> 16
                if rx[i] == 0x3210:
                    h = 0
                dst[i] = s16(h + (rx[i] >> 6))
                inc += car_offset
        else:
            for i in range(0x200):
                dst[i] = rx[i] >> 6

    # ------------------------------------------------------------- road y
    def setup_road_y(self):
        self.pos_fine_diff = (self.pos_fine - self.pos_fine_old) & 0xFFFF
        self.pos_fine_old = self.pos_fine
        if not self.horizon_set:
            self.horizon_base = 0x240
            self.horizon_set = 1
        c = self.height_ctrl
        if c == 0:
            self.height_lookup = 0
            self.init_height_seg()
        elif c == 1:
            self.init_height_seg()
        elif c == 2:
            self.do_elevation()
        elif c == 3:
            self.do_elevation_delay()
        elif c == 4:
            self.do_elevation_mixed()
        elif c == 5:
            self.do_horizon_adjust()

    def init_height_seg(self):
        self.height_index = 0
        self.height_inc = 0
        self.elevation = 0
        self.height_step = 1
        self.height_lookup_wrk = self.height_lookup
        k = self.height_lookup_wrk * 2
        a = self.win[k] | (self.win[k + 1] << 8)
        self.height_ctrl2 = self.hm8(a)
        self.step_adjust = self.hm8(a + 1) or 1
        a += 2
        c = self.height_ctrl2
        if c == 0:
            self.down_mult = self.hm8(a)
            self.up_mult = self.hm8(a + 1)
            self.height_addr = a + 2
            self.height_ctrl = 2
            self.do_elevation()
        elif c in (1, 2):
            self.height_delay = self.hm16(a)
            self.height_addr = a + 2
            self.do_height_inc = 1
            self.height_inc = 0
            self.height_end = 0x100
            self.height_ctrl = 3
            self.do_elevation_delay()
        elif c == 3:
            self.height_delay = self.hm16(a)
            self.height_addr = a + 2
            self.do_height_inc = 1
            self.height_inc = 0
            self.height_ctrl = 4
            self.do_elevation_mixed()
        elif c == 4:
            self.height_addr = a
            self.horizon_mod = self.hm16(a) - self.horizon_base
            self.height_ctrl = 5
            self.do_horizon_adjust()

    def do_elevation(self):
        self.height_step = (self.height_step + self.pos_fine_diff * 12) & 0xFFFF
        d3 = self.step_adjust
        if self.elevation == 1:
            d3 *= self.up_mult
        elif self.elevation == -1:
            d3 *= self.down_mult
        d1 = self.height_step // max(1, d3)
        d1 = min(d1, 0xFF) + 0x100
        self.height_start = self.height_end = d1
        self.height_index += self.height_inc
        self.height_inc = 0
        if self.height_start == 0x1FF:
            self.height_step = 1
            self.height_inc = 1
            self.elevation = 0
            return
        if self.height_lookup == 0 or self.height_lookup_wrk != 0:
            return
        self.height_ctrl = 1

    def do_elevation_delay(self):
        d1 = self.pos_fine_diff * 12
        self.height_index += self.height_inc
        self.height_inc = 0
        if self.height_index == 0 or self.do_height_inc == 0:
            self.height_step = (self.height_step + d1) & 0xFFFF
            d1 = min(self.height_step // self.step_adjust, 0xFF)
            self.height_start = d1
            if self.height_start > 0xFE:
                self.height_start = 0xFF
                self.height_step = 1
                self.height_inc = 1
                self.elevation = 0
            if self.height_index != 0:
                d1 = 0xFF - self.height_start
            self.height_start = d1 + 0x100
        else:
            self.height_delay = s16(self.height_delay - d1 // self.step_adjust)
            self.height_start = 0x1FF
            if self.height_delay < 0:
                self.do_height_inc = 0

    def do_elevation_mixed(self):
        d1 = (self.pos_fine_diff * 12) & 0xFFFF
        self.height_index += self.height_inc
        self.height_inc = 0
        if self.height_index >= 6:
            d3 = self.step_adjust
            if self.do_height_inc:
                self.height_delay = s16(self.height_delay - d1 // d3)
                self.height_start = 0x1FF
                self.height_end = 0x100
                if self.height_delay < 0:
                    self.height_addr += 12
                    self.do_height_inc = 0
            else:
                self.height_step = (self.height_step + d1) & 0xFFFF
                d1 = min(self.height_step // d3, 0xFF)
                self.height_start = 0x1FF - d1
                if self.height_start != 0x100:
                    return
                self.height_step = 1
                self.height_inc = 1
                self.elevation = 0
        else:
            self.height_step = (self.height_step + d1) & 0xFFFF
            d1 = min(self.height_step // 4, 0xFF) + 0x100
            self.height_start = self.height_end = d1
            if self.height_start < 0x1FF:
                return
            self.height_start = self.height_end = 0x1FF
            self.height_step = 1
            self.height_inc = 1
            self.elevation = 0

    def do_horizon_adjust(self):
        self.height_step = (self.height_step + self.pos_fine_diff * 12) & 0xFFFF
        d1 = min(self.height_step // self.step_adjust, 0xFF) + 0x100
        self.height_start = self.height_end = d1

    def set_road_y(self):
        if self.height_ctrl2 <= 3:
            self.set_y_interpolate()
        else:
            self.set_y_horizon()

    def set_y_interpolate(self):
        sl = self.section_lengths
        d2 = self.height_end
        d1 = 0x1FF - d2
        sl[0] = d1
        d2 >>= 1
        sl[1] = d2
        d3 = 0x200 - d1 - d2
        sl[3] = d3
        d3 >>= 1
        sl[2] = d3
        sl[3] -= d3
        for k in (3, 4, 5):
            d3 = sl[k]
            sl[k + 1] = d3
            d3 >>= 1
            sl[k] = d3
            sl[k + 1] -= d3
        self.length_offset = 0
        self.a1_lookup = self.height_index * 2 + self.height_addr
        self.y_addr = 0x200 + self.road_p1
        self.a3_o = 0
        self.road_unk[0] = 0x1FF
        self.road_unk[1] = 0
        self.a3_o = 2
        self.counter = 0
        nh = self.hm16(self.a1_lookup)
        self.height_final = (nh * (self.height_start - 0x100)) >> 4
        hc = (self.horizon_base + self.horizon_offset) << 4
        if self.height_ctrl2 == 2:
            hc += self.height_final
        self.change_per_entry = hc
        self.scanline = 0x200
        self.total_height = 0
        self.set_y_2044()

    def set_y_2044(self):
        while True:
            if self.change_per_entry > 0x10000:
                self.change_per_entry = 0x10000
            self.d5_o = self.change_per_entry
            sec = self.section_lengths[self.length_offset] - 1
            self.length_offset += 1
            self.scanline -= sec
            if sec >= 0:
                for _ in range(sec + 1):
                    self.total_height = s32(self.total_height + self.change_per_entry)
                    self.y_addr -= 1
                    self.road_y[self.y_addr] = s16(s32(self.total_height << 4) >> 16)
            self.counter += 1
            if self.counter != 7:
                self.read_next_height()
                continue
            self.road_unk[self.a3_o] = 0
            y = self.hm16(self.a1_lookup)
            if y != -1:
                return
            if self.height_lookup == self.height_lookup_wrk:
                self.height_lookup = 0
            self.height_ctrl = 1
            return

    def read_next_height(self):
        c = self.height_ctrl2
        if c == 1:
            self.change_per_entry += self.height_final
            return self.set_elevation()
        if c == 2:
            return self.set_elevation()
        if c == 3 and self.height_index >= 6:
            self.change_per_entry += self.height_final
            return self.set_elevation()
        self.change_per_entry = (self.hm16(self.a1_lookup) << 4) + self.d5_o
        self.a1_lookup += 2
        if self.counter != 1:
            return self.set_elevation()
        self.change_per_entry -= self.height_final
        hs = (self.horizon_base + self.horizon_offset) << 4
        if self.change_per_entry > hs:
            self.elevation = 1
        elif self.change_per_entry < hs:
            self.elevation = -1
        return self.set_elevation()

    def set_elevation(self):
        self.d5_o -= self.change_per_entry
        if self.d5_o == 0:
            return
        if self.d5_o < 0:
            self.d5_o = -self.d5_o
        self.road_unk[self.a3_o] = self.scanline
        self.a3_o += 1
        th = abs(self.total_height) << 4
        self.road_unk[self.a3_o] = s16(th >> 16)
        self.a3_o += 1

    def set_y_horizon(self):
        a0 = 0x200 + self.road_p1
        d1 = (self.horizon_mod * (self.height_start - 0x100)) >> 4
        d2 = ((self.horizon_base + self.horizon_offset) << 4) + d1
        th = 0
        for _ in range(0x200):
            th = s32(th + d2)
            a0 -= 1
            self.road_y[a0] = s16(s32(th << 4) >> 16)
        self.road_unk[0] = 0
        if self.height_start != 0x1FF:
            return
        self.horizon_base = self.hm16(self.height_addr)
        if self.height_lookup == self.height_lookup_wrk:
            self.height_lookup = 0
        self.height_ctrl = 1

    def set_horizon_y(self):
        ry = self.road_y
        ri = 0
        base = self.road_p1
        while True:
            d0 = self.road_unk[ri]
            if d0 == 0:
                break
            d7 = d0 >> 3
            d6 = (d7 + d0) - 0x1FF
            if d6 > 0:
                d7 = (d7 + d7 - d6) >> 1
                d0 = 0x1FF - d7
            d6 = d7 >> 1
            if d6 <= 2:
                break
            d1, d2, d3, d4 = d0 - d6, d0, d0 + d6, d0 + d7
            d0 -= d7
            a2 = base + d0
            v0, v1, v2, v3, v4 = (ry[base + i] for i in (d0, d1, d2, d3, d4))
            d5 = v0
            t2 = ((v2 + v0 + v4) * 0x5555) >> 16
            t1 = ((v1 + v0 + s16(t2)) * 0x5555) >> 16
            t3 = ((v3 + v4 + s16(t2)) * 0x5555) >> 16
            e0 = v0 - s16(t1)
            e1 = t1 - s16(t2)
            e2 = t2 - s16(t3)
            e3 = t3 - v4
            e0 = cdiv(e0 << 2, d6)
            e1 = cdiv(e1 << 2, d6)
            e2 = cdiv(e2 << 2, d6)
            e3 = cdiv(e3 << 2, d6)
            d5 <<= 2
            for e in (e0, e1, e2, e3):
                for _ in range(d6):
                    ry[a2] = s16(d5 >> 2)
                    a2 += 1
                    d5 -= e
            ri += 2
        self.horizon_y2 = -(ry[self.road_p3] >> 4) + 224

    def do_road_data(self):
        """Screen line (0 = top .. 223 = bottom) -> road ROM line select, or None for sky."""
        ry = self.road_y
        src = 0x200 + self.road_p1
        sel = 0x1FF
        src -= 1
        this = ry[src] >> 4
        lines = {223: sel}
        scan = 254
        y = 223
        self.sky = {}
        while True:
            sel -= 1
            if sel <= 0:
                # sky above the road (CannonBall do_road_data, "fill horizon"): colour
                # 255 - src_next - scanline, +1 every 2 lines going up; above 3Fh the
                # arcade's background shows (kept here as colour 3Fh)
                d7 = 255 - nxt - scan
                if d7 < 0:
                    d7 = 0
                k = 0
                yy = scan - 32
                while yy >= 0:
                    self.sky[yy] = min(d7 + k // 2, 0x3F)
                    k += 1
                    yy -= 1
                break
            src -= 1
            nxt = ry[src] >> 4
            if this < nxt:
                scan -= 1
                if scan <= 0:
                    break
                this = nxt
                y -= 1
                if y < 0:
                    break
                lines[y] = sel
        self.lines = lines

    # ---------------------------------------------------------- colours
    def colour_byte(self, sel):
        """low nibble: road colour bits, high nibble: ground colour index"""
        return self.colours[(self.pos_fine & 0x1F) * 512 + sel]
