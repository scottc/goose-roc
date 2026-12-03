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
    [Exit(I32), StdoutErr(Str), OsErr(Str), BumpErr(Str), WadErr(Str), GfxErr(Str), PoolErr(Str)],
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
        SlicePool.create!(List.len(file_bytes))
            .map_err(|PoolErr(e)| PoolErr(e))?

    wad =
        SlicePool.from_list!(pool, file_bytes)
            .map_err(|e| match e {
                PoolErr(m) => PoolErr(m)
                _ => PoolErr("from_list")
            })?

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

    Stdout.line!("things...")
        .map_err(|StdoutErr(e)| StdoutErr(e))?

    things_lump =
        Wad.lump_info!(wad, loaded, "THINGS")
            .map_err(|WadErr(e)| WadErr(e))?

    game0 =
        Game.load_from_things!(wad, things_lump)
            .map_err(|WadErr(e)| WadErr(e))?

    Stdout.line!("game...")
        .map_err(|StdoutErr(e)| StdoutErr(e))?

    n_actors = List.len(game0.actors)
    Stdout.line!(
        "mini doom: actors=${n_actors.to_str()} at (${game0.player.x.to_str()}, ${game0.player.y.to_str()})",
    )
        .map_err(|StdoutErr(e)| StdoutErr(e))?

    win =
        Gfx.init!("mini doom", 640, 400)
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
    => Try({}, [GfxErr(Str), WadErr(Str), OsErr(Str)])
run_loop! = |win, wad, map, game| {
    alive =
        Gfx.frame!(win)
            .map_err(|GfxErr(e)| GfxErr(e))?
    if !alive {
        Ok({})
    } else {
        Render.frame!(win, wad, map, game)?
        Gfx.present!(win)
            .map_err(|GfxErr(e)| GfxErr(e))?

        game2 = step_input!(win, wad, map, game)?
        _ =
            Os.sleep_ms!(1)
                .map_err(|OsErr(e)| OsErr(e))?
        run_loop!(win, wad, map, game2)
    }
}

step_input! :
    U64,
    SlicePool.Slice,
    Map.State,
    Game.Model
    => Try(Game.Model, [GfxErr(Str), WadErr(Str)])
step_input! = |win, wad, map, game| {
    g1 = key_turn!(win, game)?
    key_move!(win, wad, map, g1)
}

key_turn! : U64, Game.Model => Try(Game.Model, [GfxErr(Str)])
key_turn! = |win, game| {
    left =
        Gfx.key_down!(win, "Left")
            .map_err(|GfxErr(e)| GfxErr(e))?
    right =
        Gfx.key_down!(win, "Right")
            .map_err(|GfxErr(e)| GfxErr(e))?
    turn_speed : F32
    turn_speed = 0.06.F32
    yaw2 =
        if left {
            game.player.yaw + turn_speed
        } else if right {
            game.player.yaw - turn_speed
        } else {
            game.player.yaw
        }
    player2 = {
        x: game.player.x,
        y: game.player.y,
        z: game.player.z,
        yaw: yaw2,
        health: game.player.health,
    }
    Ok(
        {
            player: player2,
            actors: game.actors,
            have_start: game.have_start,
        },
    )
}

key_move! :
    U64,
    SlicePool.Slice,
    Map.State,
    Game.Model
    => Try(Game.Model, [GfxErr(Str), WadErr(Str)])
key_move! = |win, wad, map, game| {
    forward =
        Gfx.key_down!(win, "W")
            .map_err(|GfxErr(e)| GfxErr(e))?
    back =
        Gfx.key_down!(win, "S")
            .map_err(|GfxErr(e)| GfxErr(e))?
    speed : F32
    speed = 8.0.F32
    zero : F32
    zero = 0.0.F32
    dist =
        if forward {
            speed
        } else if back {
            -speed
        } else {
            zero
        }
    if dist == zero {
        Ok(game)
    } else {
        Game.try_forward!(wad, game, map, dist)
            .map_err(|WadErr(e)| WadErr(e))
    }
}
