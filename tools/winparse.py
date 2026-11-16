import struct, sys, io

def u32(b, o): return struct.unpack_from('<I', b, o)[0]

def parse(path):
    with open(path, 'rb') as f:
        data = f.read()
    assert data[0:4] == b'FORM', 'not a FORM file'
    total = u32(data, 4)
    o = 8
    chunks = {}
    order = []
    end = 8 + total
    while o < end:
        name = data[o:o+4].decode('latin1'); size = u32(data, o+4)
        chunks[name] = (o+8, size)
        order.append((name, size))
        o += 8 + size
    return data, chunks, order

def read_string_at(data, charptr):
    # length is u32 immediately before char data
    try:
        ln = u32(data, charptr-4)
        raw = data[charptr:charptr+ln]
        return raw.decode('utf-8', 'replace')
    except Exception:
        return None

def ptr_list(data, off):
    # pointer-list chunk: u32 count, then count u32 pointers
    count = u32(data, off)
    ptrs = [u32(data, off+4+4*i) for i in range(count)]
    return count, ptrs

def main(path):
    data, chunks, order = parse(path)
    print('FILE:', path, 'size', len(data))
    print('\n== CHUNKS (name, size) ==')
    for n, s in order:
        print(f'  {n}  {s:,}')

    # GEN8
    if 'GEN8' in chunks:
        go, gs = chunks['GEN8']
        debug = data[go]
        bytecode = data[go+1]
        filename_ptr = u32(data, go+4)
        config_ptr = u32(data, go+8)
        last_obj = u32(data, go+12)
        last_tile = u32(data, go+16)
        game_id = u32(data, go+20)
        # 16 bytes guid at go+24
        name_ptr = u32(data, go+40)
        major = u32(data, go+44); minor = u32(data, go+48)
        release = u32(data, go+52); build = u32(data, go+56)
        print('\n== GEN8 ==')
        print('  bytecodeVersion:', bytecode, ' debugDisabled:', debug)
        print('  filename:', read_string_at(data, filename_ptr))
        print('  config  :', read_string_at(data, config_ptr))
        print('  game_id :', game_id)
        print('  name    :', read_string_at(data, name_ptr))
        print(f'  version : {major}.{minor}.{release}.{build}')
        print('  lastObj :', last_obj, ' lastTile:', last_tile)

    def names_of(chunk):
        if chunk not in chunks: return None
        off, size = chunks[chunk]
        count, ptrs = ptr_list(data, off)
        out = []
        for p in ptrs:
            # object/room/sprite/script defs start with u32 name ptr
            try:
                nameptr = u32(data, p)
                out.append(read_string_at(data, nameptr))
            except Exception:
                out.append(None)
        return count, out

    for ch in ('OBJT','ROOM','SPRT','SCPT','SOND','BGND','SHDR','EXTN','FONT','TMLN','PATH'):
        r = names_of(ch)
        if r:
            count, names = r
            print(f'\n== {ch} count={count} ==')

    # dump full lists for the important ones
    for ch in ('OBJT','SCPT','ROOM'):
        r = names_of(ch)
        if r:
            count, names = r
            print(f'\n== {ch} ALL ({count}) ==')
            for nm in names:
                print('  ', nm)

if __name__ == '__main__':
    main(sys.argv[1])
