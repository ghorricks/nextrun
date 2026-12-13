"""A stand-in NextPi on the emulator's UART: a shell that echoes what's typed and
answers the commands Next-Run sends (pisnd.asm), takes the raw uploads, and plays
nrsound (records the commands it would get)."""
import gzip
import re


class FakePi:
    def __init__(self, nrsound_arm, snd_bin, persistent=False, installed=None):
        self.rx = []                  # bytes for the Next
        self.line = bytearray()
        self.raw_left = 0             # bytes still to take for "head -c"
        self.raw = bytearray()
        self.after_raw = None
        self.files = {}               # path -> bytes
        self.nrsound_arm, self.snd_bin = nrsound_arm, snd_bin
        self.persistent = persistent
        self.running = False
        self.cmds = []                # nrsound: decoded commands
        self.pkt = bytearray()
        self.log = []
        if installed:
            for p in ("nrsound", "snd.bin", "v1"):
                self.files[installed + "/" + p] = b"x"

    def say(self, text):
        self.rx += list(text.encode())

    def tx(self, b):
        if self.raw_left:
            self.raw.append(b)
            self.raw_left -= 1
            if not self.raw_left:
                self.after_raw()
            return
        if self.running:
            return self.nrsound_byte(b)
        if b == 3:
            self.say("^C\r\nSUP> ")
            self.line = bytearray()
            return
        if b == 13:
            self.say("\r\n")
            line = self.line.decode()
            self.line = bytearray()
            self.log.append(line)
            return self.run(line)
        self.line.append(b)
        self.rx.append(b)              # echo

    def run(self, line):
        if not line:
            return self.say("SUP> ")
        if line.startswith("test -f"):
            for d, tag in (("/opt/nextrun", "P"), ("/ram/nr", "R")):
                if d + "/v1" in self.files:
                    self.say(f"NR{tag}\n")
            return self.say("NRX\nSUP> ")
        m = re.search(r"head -c (\d+) > (\S+);", line)
        if m:
            n, name = int(m.group(1)), m.group(2)
            self.say("RDY\n")
            self.raw, self.raw_left = bytearray(), n

            def done():
                self.files["/ram/nr/" + name] = bytes(self.raw)
                self.say("DN\r\nSUP> ")
            self.after_raw = done
            return
        if line.startswith("gunzip"):
            gz = self.files.get("/ram/nr/nrsound.gz")
            try:
                ok = gzip.decompress(gz) == self.nrsound_arm
            except Exception:
                ok = False
            if ok and self.files.get("/ram/nr/snd.bin") == self.snd_bin:
                self.files["/ram/nr/nrsound"] = self.nrsound_arm
                self.files["/ram/nr/v1"] = b"1\n"
                self.say("NROK\n")
            else:
                self.log.append("BAD UPLOAD")
            return self.say("SUP> ")
        if line.startswith("(nextpi-admin_enable"):
            if self.persistent:
                for p in ("nrsound", "snd.bin", "v1"):
                    self.files["/opt/nextrun/" + p] = self.files["/ram/nr/" + p]
            return self.say("NRDN\nSUP> ")
        m = re.match(r"(\S+)/nrsound (\S+)$", line)
        if m and m.group(1) + "/nrsound" in self.files:
            self.running = True
            return self.say("NRSOUND OK\r\n")
        self.say("bash: unknown\r\nSUP> ")

    def nrsound_byte(self, b):
        p = self.pkt
        if not p and b not in (1, 2, 3, 4, 5):
            return
        p.append(b)
        need = {1: 2, 2: 8, 3: 1, 4: 1, 5: 2}[p[0]]
        if len(p) < need:
            return
        self.cmds.append(bytes(p))
        if p[0] == 3:
            self.running = False
            self.say("SUP> ")
        if p[0] == 4:
            self.say("K")
        self.pkt = bytearray()
