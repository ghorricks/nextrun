"""OutRun's engine, revs and gears (after CannonBall's oferrari.cpp), one 30Hz tick at a time.
Reference for the Z80 'physics' code. Tables come from the user's ROM (pack.py)."""

MAX_SPEED = 0x1260000
ACC_INC = 16                      # digital pedal ramp per tick (CannonBall default pedal speed 4 * 4)


def sdiv(a, b):
    q = abs(a) // abs(b)
    return q if (a >= 0) == (b >= 0) else -q


class Engine:
    def __init__(self, rev_inc, torque_tab):
        self.rev_inc, self.torque_tab = rev_inc, torque_tab
        self.revs = 0
        self.torque = 0x1000
        self.torque_index = 0x1F
        self.gear_value = self.gear_bak = 0
        self.gear_counter = 0
        self.rev_adjust = 0
        self.acc = [0, 0, 0]
        self.brk = [0, 0, 0]
        self.input_acc = self.input_brake = 0
        self.car_inc_old = 0
        self.speed = 0
        self.brake_subtract = 0

    def tick(self, accel, brake, gear, on_road=True):
        # pedals ramp (OInputs::digital_pedals)
        self.input_acc = min(255, self.input_acc + ACC_INC) if accel else max(0, self.input_acc - ACC_INC)
        self.input_brake = min(255, self.input_brake + ACC_INC) if brake else max(0, self.input_brake - ACC_INC)
        # car_acc_brake: 4-tick smoothing, off-road cut
        a = (self.input_acc + sum(self.acc)) >> 2
        self.acc = [self.input_acc] + self.acc[:2]
        if not on_road:
            a = (a * 3) // 10 if self.gear_value else (a * 6) // 10
        accel_value = a
        b = (self.input_brake + sum(self.brk)) >> 2
        self.brk = [self.input_brake] + self.brk[:2]
        brake_value = b
        self.gear_bak = self.gear_value
        self.gear_value = gear
        # revs / torque
        d2 = self.revs // self.torque
        if self.gear_counter == 0:
            d1 = self.torque_index
            if self.gear_value:
                if not self.gear_bak:
                    self.gear_counter = 4
                elif d1 != 0x1F:
                    d1 += 1
            else:
                if self.gear_bak:
                    self.gear_counter = 4
                elif d1 < 0x10:
                    d1 += 1
                elif d1 > 0x10:
                    d1 = max(0x10, d1 - 4)
            self.torque_index = d1
            self.gear_bak = self.gear_value
        t = self.torque_tab[self.torque_index]
        self.torque = t
        d2 = (d2 & 0xFFFF) * t
        accel_copy = accel_value << 16
        rn = 0
        if self.gear_counter:
            self.gear_counter -= 1
            self.rev_adjust -= self.rev_adjust >> 4
            rn = self.rev_adjust
        elif d2 != accel_copy:
            if accel_copy >= d2:
                ra = self.rev_inc[min(255, d2 >> 16)]
                if self.speed <= 0x14:
                    ra <<= 1
                rn = (((t * t) >> 12) * ra) << 1
            else:
                rn = -((0x440 * t) >> 4)
                if not on_road:
                    rn <<= 2
        # brake
        if brake_value < 0x80:
            bs = 0
        elif brake_value < 0xA0:
            bs = -0x8800
        elif brake_value < 0xC0:
            bs = -0x8800 * 3
        elif brake_value < 0xE0:
            bs = -0x8800 * 5
        else:
            bs = -0x8800 * 9
        self.brake_subtract = bs
        rn = max(-0x44000, rn + bs)
        d2 += rn
        self.rev_adjust = rn
        d2 = max(0, min(0x13C0000, d2))
        # revs -> speed
        self.revs = d2
        d2 = ((d2 >> 16) * 0x1A90) >> 8
        d2 = (d2 << 16) >> 4
        d2 = (d2 // t) * 0x480
        d2 = max(0, min(MAX_SPEED, d2))
        # smooth the change
        diff = self.car_inc_old - (d2 >> 16)
        if diff < 0:
            adj = 1 if self.speed <= 0x28 else 2
            if -diff > 2:
                d2 = (self.car_inc_old + adj) << 16
        elif diff > 0:
            adj = 8 if bs else 2
            if diff > adj:
                d2 = (self.car_inc_old - adj) << 16
        self.speed = d2 >> 16
        self.car_inc_old = self.speed
        return self.speed
