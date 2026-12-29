# Compare the __versions table of an ELF64 LE kernel module with a Module.symvers file.
import struct, sys
ko, symvers = sys.argv[1], sys.argv[2]
d = open(ko, 'rb').read()
shoff, = struct.unpack_from('<Q', d, 0x28)
shentsize, shnum, shstrndx = struct.unpack_from('<HHH', d, 0x3A)
secs = [struct.unpack_from('<IIQQQQIIQQ', d, shoff + i * shentsize) for i in range(shnum)]
stroff = secs[shstrndx][4]
def name(s):
    o = stroff + s[0]; return d[o:d.index(b'\0', o)].decode()
vs = [s for s in secs if name(s) == '__versions'][0]
want = {}
for off in range(vs[4], vs[4] + vs[5], 64):
    crc, = struct.unpack_from('<Q', d, off)
    sym = d[off + 8:off + 64].split(b'\0')[0].decode()
    want[sym] = crc & 0xffffffff
have = {}
for line in open(symvers):
    p = line.split('\t')
    if len(p) >= 2: have[p[1]] = int(p[0], 16)
bad = [(s, c, have.get(s)) for s, c in sorted(want.items()) if have.get(s) != c]
print(f"symbols in module: {len(want)}, mismatched/missing: {len(bad)}")
for s, c, h in bad:
    print(f"  {s}: module={c:#010x} kernel={'MISSING' if h is None else f'{h:#010x}'}")
sys.exit(1 if bad else 0)
