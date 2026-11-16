"""Minimal VCDIFF (RFC 3284) decoder, enough for xdelta3 patches without secondary
compression. Research tool: applies a third-party .xdelta to a COPY of data.win so
the result can be decompiled and compared.  usage: vcdiff.py <source> <patch> <out>"""
import sys, zlib


def varint(b, p):
    v = 0
    while True:
        c = b[p]; p += 1
        v = (v << 7) | (c & 0x7F)
        if not c & 0x80:
            return v, p


def build_table():
    NOOP, ADD, RUN, COPY = 0, 1, 2, 3
    t = [(RUN, 0, 0, NOOP, 0, 0)]
    for s in range(0, 18):
        t.append((ADD, s, 0, NOOP, 0, 0))
    for m in range(9):
        t.append((COPY, 0, m, NOOP, 0, 0))
        for s in range(4, 19):
            t.append((COPY, s, m, NOOP, 0, 0))
    for m in range(6):
        for a in range(1, 5):
            for c in range(4, 7):
                t.append((ADD, a, 0, COPY, c, m))
    for m in range(6, 9):
        for a in range(1, 5):
            t.append((ADD, a, 0, COPY, 4, m))
    for m in range(9):
        t.append((COPY, 4, m, ADD, 1, 0))
    assert len(t) == 256
    return t


def decode(src, patch):
    assert patch[:3] == b"\xd6\xc3\xc4", "not VCDIFF"
    p = 4
    hdr = patch[p]; p += 1
    assert not hdr & 0x01, "secondary compression not supported"
    assert not hdr & 0x02, "custom code table not supported"
    if hdr & 0x04:
        n, p = varint(patch, p); p += n
    table = build_table()
    out = bytearray()
    while p < len(patch):
        wi = patch[p]; p += 1
        seg_len = seg_pos = 0
        if wi & 3:
            seg_len, p = varint(patch, p)
            seg_pos, p = varint(patch, p)
        _dlen, p = varint(patch, p)
        tlen, p = varint(patch, p)
        di = patch[p]; p += 1
        assert di == 0, "compressed sections not supported"
        dl, p = varint(patch, p)
        il, p = varint(patch, p)
        al, p = varint(patch, p)
        adler = None
        if wi & 4:
            adler = int.from_bytes(patch[p:p + 4], "big"); p += 4
        data = patch[p:p + dl]; p += dl
        inst = patch[p:p + il]; p += il
        addr = patch[p:p + al]; p += al
        seg = src[seg_pos:seg_pos + seg_len] if wi & 1 else bytes(out[seg_pos:seg_pos + seg_len])
        tgt = bytearray()
        dp = ip = ap = 0
        near = [0] * 4; ni = 0
        same = [0] * (3 * 256)
        while ip < len(inst):
            e = table[inst[ip]]; ip += 1
            for typ, size, mode in ((e[0], e[1], e[2]), (e[3], e[4], e[5])):
                if typ == 0:
                    continue
                if size == 0:
                    size, ip = varint(inst, ip)
                if typ == 1:
                    tgt += data[dp:dp + size]; dp += size
                elif typ == 2:
                    tgt += bytes([data[dp]]) * size; dp += 1
                else:
                    here = seg_len + len(tgt)
                    if mode == 0:
                        a, ap = varint(addr, ap)
                    elif mode == 1:
                        a, ap = varint(addr, ap); a = here - a
                    elif mode < 6:
                        a, ap = varint(addr, ap); a += near[mode - 2]
                    else:
                        a = same[(mode - 6) * 256 + addr[ap]]; ap += 1
                    near[ni] = a; ni = (ni + 1) & 3
                    same[a % 768] = a
                    if a + size <= seg_len:
                        tgt += seg[a:a + size]
                    else:
                        for i in range(size):          # may overlap the target
                            q = a + i
                            tgt.append(seg[q] if q < seg_len else tgt[q - seg_len])
        assert len(tgt) == tlen, "window length mismatch"
        if adler is not None:
            assert zlib.adler32(bytes(tgt)) == adler, "adler32 mismatch"
        out += tgt
    return bytes(out)


if __name__ == "__main__":
    s, pt, o = sys.argv[1:4]
    res = decode(open(s, "rb").read(), open(pt, "rb").read())
    open(o, "wb").write(res)
    print(f"ok: {len(res)} bytes -> {o}")
