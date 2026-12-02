## WAD loader – bytes live in a SlicePool; Loaded never owns the buffer
import pf.SlicePool

Wad := {}.
{
    Loaded : {
        dir_off : U64,
        count   : U64,
    }

    Lump : { name : Str, start : U64, size : U64 }

    len : SlicePool.Slice -> U64
    len = |s| SlicePool.len(s)

    u8_at! : SlicePool.Slice, U64 => Try(U8, [WadErr(Str)])
    u8_at! = |data, at| {
        if at >= SlicePool.len(data) {
            Err(WadErr("truncated"))
        } else {
            match SlicePool.get_byte!(data, at) {
                Ok(b) => Ok(b)
                Err(PoolErr(_)) => Err(WadErr("pool"))
                Err(OutOfBounds) => Err(WadErr("truncated"))
            }
        }
    }

    u16le! : SlicePool.Slice, U64 => Try(U64, [WadErr(Str)])
    u16le! = |data, at| {
        a = u8_at!(data, at)?
        b = u8_at!(data, at + 1)?
        Ok(a.to_u64() + b.to_u64() * 256)
    }

    u32le! : SlicePool.Slice, U64 => Try(U64, [WadErr(Str)])
    u32le! = |data, at| {
        b0 = u8_at!(data, at)?
        b1 = u8_at!(data, at + 1)?
        b2 = u8_at!(data, at + 2)?
        b3 = u8_at!(data, at + 3)?
        Ok(
            b0.to_u64()
            + b1.to_u64() * 256
            + b2.to_u64() * 65536
            + b3.to_u64() * 16777216,
        )
    }

    name8_go! : SlicePool.Slice, U64, U64, List(U8) => Try(Str, [WadErr(Str)])
    name8_go! = |data, at, i, chars| {
        if i >= 8 {
            match Str.from_utf8(chars) {
                Ok(s) => Ok(s)
                Err(_) => Err(WadErr("name not utf8"))
            }
        } else {
            b = u8_at!(data, at + i)?
            if b == 0 {
                match Str.from_utf8(chars) {
                    Ok(s) => Ok(s)
                    Err(_) => Err(WadErr("name not utf8"))
                }
            } else {
                name8_go!(data, at, i + 1, List.append(chars, b))
            }
        }
    }

    name8! : SlicePool.Slice, U64 => Try(Str, [WadErr(Str)])
    name8! = |data, at| {
        name8_go!(data, at, 0, [])
    }

    sig_iwad : U8, U8, U8, U8 -> Bool
    sig_iwad = |s0, s1, s2, s3| {
        if s0 == 73 {
            if s1 == 87 {
                if s2 == 65 {
                    s3 == 68
                } else {
                    False
                }
            } else {
                False
            }
        } else {
            False
        }
    }

    sig_pwad : U8, U8, U8, U8 -> Bool
    sig_pwad = |s0, s1, s2, s3| {
        if s0 == 80 {
            if s1 == 87 {
                if s2 == 65 {
                    s3 == 68
                } else {
                    False
                }
            } else {
                False
            }
        } else {
            False
        }
    }

    find_lump_go! : SlicePool.Slice, U64, U64, U64, Str => Try(Lump, [WadErr(Str)])
    find_lump_go! = |wad, dir_off, count, i, name| {
        if i >= count {
            Err(WadErr("missing lump"))
        } else {
            off = dir_off + i * 16
            start = u32le!(wad, off)?
            size = u32le!(wad, off + 4)?
            n = name8!(wad, off + 8)?
            if n == name {
                Ok({ name: n, start, size })
            } else {
                find_lump_go!(wad, dir_off, count, i + 1, name)
            }
        }
    }

    find_lump! : SlicePool.Slice, Loaded, Str => Try(Lump, [WadErr(Str)])
    find_lump! = |wad, loaded, name| {
        find_lump_go!(wad, loaded.dir_off, loaded.count, 0, name)
    }

    i16le_f32! : SlicePool.Slice, U64 => Try(F32, [WadErr(Str)])
    i16le_f32! = |data, at| {
        lo = u8_at!(data, at)?
        hi = u8_at!(data, at + 1)?
        raw = lo.to_u64() + hi.to_u64() * 256
        if raw >= 32768 {
            neg = (65536 - raw).to_f32()
            Ok(0 - neg)
        } else {
            Ok(raw.to_f32())
        }
    }

    ## Lump as offsets into the WAD slice (no copy).
    lump_info! : SlicePool.Slice, Loaded, Str => Try(Lump, [WadErr(Str)])
    lump_info! = |wad, loaded, name| {
        find_lump!(wad, loaded, name)
    }

    records_info! : SlicePool.Slice, Loaded, Str, U64 => Try(Lump, [WadErr(Str)])
    records_info! = |wad, loaded, name, rec_size| {
        lump = find_lump!(wad, loaded, name)?
        if lump.size == 0 {
            Err(WadErr("empty lump"))
        } else if rec_size == 0 {
            Err(WadErr("bad record size"))
        } else if lump.size % rec_size != 0 {
            Err(WadErr("bad record size"))
        } else {
            Ok(lump)
        }
    }

    load_from_slice! : SlicePool.Slice => Try(Loaded, [WadErr(Str)])
    load_from_slice! = |data| {
        if SlicePool.len(data) < 12 {
            Err(WadErr("truncated WAD header"))
        } else {
            s0 = u8_at!(data, 0)?
            s1 = u8_at!(data, 1)?
            s2 = u8_at!(data, 2)?
            s3 = u8_at!(data, 3)?
            if sig_iwad(s0, s1, s2, s3) {
                load_directory!(data)
            } else if sig_pwad(s0, s1, s2, s3) {
                load_directory!(data)
            } else {
                Err(WadErr("expected IWAD or PWAD"))
            }
        }
    }

    load_directory! : SlicePool.Slice => Try(Loaded, [WadErr(Str)])
    load_directory! = |data| {
        count = u32le!(data, 4)?
        directory = u32le!(data, 8)?
        if count > 65536 {
            Err(WadErr("bad WAD directory count"))
        } else if directory + count * 16 > SlicePool.len(data) {
            Err(WadErr("directory past end of WAD"))
        } else {
            Ok({
                dir_off: directory,
                count: count,
            })
        }
    }
}
