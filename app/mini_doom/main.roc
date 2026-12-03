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

# mini_doom STEP
step_dt : F32
step_dt = 1.0.F32 / 60.0.F32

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

    things_lump =
        Wad.lump_info!(wad, loaded, "THINGS")
            .map_err(|WadErr(e)| WadErr(e))?

    game0 =
        Game.load_from_things!(wad, things_lump)
            .map_err(|WadErr(e)| WadErr(e))?

    Stdout.line!(
        "mini doom: actors=${List.len(game0.actors).to_str()} at (${game0.player.x.to_str()}, ${game0.player.y.to_str()})",
    )
        .map_err(|StdoutErr(e)| StdoutErr(e))?

    win =
        Gfx.init!("mini doom", 640, 400)
            .map_err(|GfxErr(e)| GfxErr(e))?

    _ =
        Gfx.set_mouse_relative!(win, True)
            .map_err(|GfxErr(e)| GfxErr(e))?

    run_loop!(win, wad, map, game0, 0.0.F32)?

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
    Game.Model,
    F32
    => Try({}, [GfxErr(Str), WadErr(Str), OsErr(Str)])
run_loop! = |win, wad, map, game, acc0| {
    alive =
        Gfx.frame!(win)
            .map_err(|GfxErr(e)| GfxErr(e))?
    if !alive {
        Ok({})
    } else {
        # Fixed 1/60 physics step (avoids F64/F32 delta_time friction).
        # When Gfx.delta_time! is F32, replace step_dt with clamped real dt.
        game2 = step_fixed!(win, wad, map, game, acc0 + step_dt)?

        Render.frame!(win, wad, map, game2.model)?
        Gfx.present!(win)
            .map_err(|GfxErr(e)| GfxErr(e))?

        run_loop!(win, wad, map, game2.model, game2.acc)
    }
}

StepState : { model : Game.Model, acc : F32 }

step_fixed! :
    U64,
    SlicePool.Slice,
    Map.State,
    Game.Model,
    F32
    => Try(StepState, [GfxErr(Str), WadErr(Str)])
step_fixed! = |win, wad, map, game, acc| {
    if acc < step_dt {
        Ok({ model: game, acc: acc })
    } else {
        g1 = step_input!(win, wad, map, game)?
        step_fixed!(win, wad, map, g1, acc - step_dt)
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
    # mini_doom ~2.2 rad/s
    turn = 2.2.F32 * step_dt
    yaw2 =
        if left {
            game.player.yaw - turn
        } else if right {
            game.player.yaw + turn
        } else {
            game.player.yaw
        }

    # mouse turn
    md =
        Gfx.mouse_delta!(win)
            .map_err(|GfxErr(e)| GfxErr(e))?
    # mini_doom: yaw -= delta.x * 0.003
    yaw3 = yaw2 - md.dx * 0.003.F32

    Ok({
        player: {
            x: game.player.x,
            y: game.player.y,
            z: game.player.z,
            yaw: yaw3,
            health: game.player.health,
        },
        actors: game.actors,
        have_start: game.have_start,
    })
}

key_move! :
    U64,
    SlicePool.Slice,
    Map.State,
    Game.Model
    => Try(Game.Model, [GfxErr(Str), WadErr(Str)])
key_move! = |win, wad, map, game| {
    w =
        Gfx.key_down!(win, "W")
            .map_err(|GfxErr(e)| GfxErr(e))?
    s =
        Gfx.key_down!(win, "S")
            .map_err(|GfxErr(e)| GfxErr(e))?
    a =
        Gfx.key_down!(win, "A")
            .map_err(|GfxErr(e)| GfxErr(e))?
    d =
        Gfx.key_down!(win, "D")
            .map_err(|GfxErr(e)| GfxErr(e))?
    shift =
        Gfx.key_down!(win, "Left Shift")
            .map_err(|GfxErr(e)| GfxErr(e))?

    # mini_doom: walk 170, run 260 map units/s
    speed =
        if shift {
            260.0.F32 * step_dt
        } else {
            170.0.F32 * step_dt
        }
    zero = 0.0.F32

    # forward = (cos yaw, sin yaw); +speed = W
    fwd =
        if w {
            speed
        } else if s {
            -speed
        } else {
            zero
        }
    # right = (sin yaw, -cos yaw); +speed = D
    side =
        if d {
            -speed
        } else if a {
            speed
        } else {
            zero
        }

    g1 : Game.Model
    g1 =
        if fwd == zero {
            game
        } else {
            Game.try_forward!(wad, map, game, fwd)
                .map_err(|WadErr(e)| WadErr(e))?
        }

    if side == zero {
        Ok(g1)
    } else {
        Game.try_strafe!(wad, map, g1, side)
            .map_err(|WadErr(e)| WadErr(e))
    }
}
