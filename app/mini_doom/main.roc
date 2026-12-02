app [main!] {
    pf: platform "../../platform/main.roc",
}

import pf.Stdout
import pf.Os
import pf.Bump
import pf.Gfx
import pf.SlicePool
import Wad
import Map
import Game
import Render

default_wad : Str
default_wad = "data/freedoom1-e1m1.wad"

main! : List(Str) => Try(
    {},
    [
        Exit(I32),
        StdoutErr(Str),
        OsErr(Str),
        BumpErr(Str),
        WadErr(Str),
        GfxErr(Str),
        PoolErr(Str),
    ],
)
main! = |_args| {
    Bump.set_limit_bytes!(128 * 1024 * 1024)
        .map_err(|BumpErr(e)| BumpErr(e))?

    Stdout.line!("mini doom: reading ${default_wad}")
        .map_err(|StdoutErr(e)| StdoutErr(e))?

    file_bytes =
        Os.read_file!(default_wad)
            .map_err(|OsErr(e)| OsErr(e))?

    Stdout.line!("read bytes...")
        .map_err(|StdoutErr(e)| StdoutErr(e))?

    pool =
        SlicePool.create!(List.len(file_bytes) + 4096)
            .map_err(|PoolErr(e)| PoolErr(e))?

    wad =
        SlicePool.from_list!(pool, file_bytes)
            .map_err(|PoolErr(e)| PoolErr(e))?

    loaded =
        Wad.load_from_slice!(wad)
            .map_err(|WadErr(e)| WadErr(e))?

    Stdout.line!("loaded...")
        .map_err(|StdoutErr(e)| StdoutErr(e))?

    map =
        Map.load!(wad, loaded)
            .map_err(|WadErr(e)| WadErr(e))?

    Stdout.line!("map...")
        .map_err(|StdoutErr(e)| StdoutErr(e))?

    things =
        Wad.lump_info!(wad, loaded, "THINGS")
            .map_err(|WadErr(e)| WadErr(e))?

    Stdout.line!("things...")
        .map_err(|StdoutErr(e)| StdoutErr(e))?

    game0 =
        Game.load_from_things!(wad, things)
            .map_err(|WadErr(e)| WadErr(e))?

    Stdout.line!("game...")
        .map_err(|StdoutErr(e)| StdoutErr(e))?

    n = List.len(game0.actors).to_str()
    px = game0.player.x.to_str()
    py = game0.player.y.to_str()
    Stdout.line!("mini doom: actors=${n} at (${px}, ${py})")
        .map_err(|StdoutErr(e)| StdoutErr(e))?

    win =
        Gfx.init!("goose-roc mini doom", 640, 400)
            .map_err(|GfxErr(e)| GfxErr(e))?

    run_loop!(win, wad, map, game0)?

    Gfx.shutdown!(win)
        .map_err(|GfxErr(e)| GfxErr(e))?

    SlicePool.destroy!(pool)
        .map_err(|PoolErr(e)| PoolErr(e))?

    Ok({})
}

run_loop! :
    U64,
    SlicePool.Slice,
    Map.State,
    Game.Model
    => Try({}, [GfxErr(Str), WadErr(Str)])
run_loop! = |win, wad, map, game| {
    Render.frame!(win, wad, map, game)?
    Gfx.present!(win)
        .map_err(|GfxErr(e)| GfxErr(e))?

    game2 = step_input!(win, wad, map, game)?
    _ = Os.sleep_ms!(16)
    run_loop!(win, wad, map, game2)
}

step_input! :
    U64,
    SlicePool.Slice,
    Map.State,
    Game.Model
    => Try(Game.Model, [GfxErr(Str), WadErr(Str)])
step_input! = |win, wad, map, game| {
    g1 = key_move!(win, wad, map, game, "w", 8.0)?
    g2 = key_move!(win, wad, map, g1, "s", -8.0)?
    g3 = key_turn!(win, g2, "a", -0.08)?
    g4 = key_turn!(win, g3, "d", 0.08)?
    Ok(g4)
}

key_move! :
    U64,
    SlicePool.Slice,
    Map.State,
    Game.Model,
    Str,
    F32
    => Try(Game.Model, [GfxErr(Str), WadErr(Str)])
key_move! = |win, wad, map, game, key, dist| {
    down =
        Gfx.key_down!(win, key)
            .map_err(|GfxErr(e)| GfxErr(e))?
    if down {
        Game.try_forward!(wad, game, map, dist)
    } else {
        Ok(game)
    }
}

key_turn! : U64, Game.Model, Str, F32 => Try(Game.Model, [GfxErr(Str)])
key_turn! = |win, game, key, da| {
    down =
        Gfx.key_down!(win, key)
            .map_err(|GfxErr(e)| GfxErr(e))?
    if down {
        Ok(Game.turn(game, da))
    } else {
        Ok(game)
    }
}
