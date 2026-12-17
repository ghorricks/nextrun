import sys, capstone, struct
rom=open(sys.argv[1],'rb').read()
start=int(sys.argv[2],16); end=int(sys.argv[3],16)
md=capstone.Cs(capstone.CS_ARCH_M68K, capstone.CS_MODE_BIG_ENDIAN|capstone.CS_MODE_M68K_000)
out=open(sys.argv[4],'w')
pc=start
while pc<end:
    got=False
    for i in md.disasm(rom[pc:end],pc):
        out.write(f"{i.address:06X}: {i.mnemonic} {i.op_str}\n"); pc=i.address+i.size; got=True
    if pc<end:
        out.write(f"{pc:06X}: dc.w ${struct.unpack('>H',rom[pc:pc+2])[0]:04X}\n"); pc+=2
