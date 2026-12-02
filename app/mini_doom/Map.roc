import pf.SlicePool
import Wad

Map := {}.
{
    Line : {
        ax : F32,
        ay : F32,
        bx : F32,
        by : F32,
        flags : U64,
        special : U64,
        tag : U64,
        front : U64,
        back : U64,
    }

    State : {
        ld_start : U64,
        ld_size  : U64,
        ld_count : U64,
        vx_start : U64,
        vx_size  : U64,
    }

    empty : State
    empty = {
        ld_start: 0,
        ld_size: 0,
        ld_count: 0,
        vx_start: 0,
        vx_size: 0,
    }

    vertex_at! : SlicePool.Slice, State, U64 => Try({ x : F32, y : F32 }, [WadErr(Str)])
    vertex_at! = |wad, map, idx| {
        off = map.vx_start + idx * 4
        if off + 4 > map.vx_start + map.vx_size {
            Err(WadErr("vertex oob"))
        } else {
            x = Wad.i16le_f32!(wad, off)?
            y = Wad.i16le_f32!(wad, off + 2)?
            Ok({ x, y })
        }
    }

    get_line! : SlicePool.Slice, State, U64 => Try(Line, [WadErr(Str)])
    get_line! = |wad, map, i| {
        if i >= map.ld_count {
            Err(WadErr("linedef oob"))
        } else {
            off = map.ld_start + i * 14
            ai = Wad.u16le!(wad, off)?
            bi = Wad.u16le!(wad, off + 2)?
            flags = Wad.u16le!(wad, off + 4)?
            special = Wad.u16le!(wad, off + 6)?
            tag = Wad.u16le!(wad, off + 8)?
            front = Wad.u16le!(wad, off + 10)?
            back = Wad.u16le!(wad, off + 12)?
            va = vertex_at!(wad, map, ai)?
            vb = vertex_at!(wad, map, bi)?
            Ok({
                ax: va.x,
                ay: va.y,
                bx: vb.x,
                by: vb.y,
                flags,
                special,
                tag,
                front,
                back,
            })
        }
    }

    load! : SlicePool.Slice, Wad.Loaded => Try(State, [WadErr(Str)])
    load! = |wad, loaded| {
        ld = Wad.records_info!(wad, loaded, "LINEDEFS", 14)?
        vx = Wad.records_info!(wad, loaded, "VERTEXES", 4)?
        Ok({
            ld_start: ld.start,
            ld_size: ld.size,
            ld_count: ld.size / 14,
            vx_start: vx.start,
            vx_size: vx.size,
        })
    }
}
