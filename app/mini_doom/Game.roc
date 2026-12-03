## Game state: player, things, movement, collision.
import pf.SlicePool
import Wad
import Map

Game := {}.
{
    Player : {
        x : F32,
        y : F32,
        z : F32,
        yaw : F32,
        health : I64,
    }

    Actor : {
        x : F32,
        y : F32,
        z : F32,
        kind : U64,
        radius : F32,
        solid : Bool,
        alive : Bool,
    }

    Model : {
        player : Player,
        actors : List(Actor),
        have_start : Bool,
    }

    player_radius : F32
    player_radius = 16.0

    cos_approx : F32 -> F32
    cos_approx = |a| {
        tau = 6.283185307.F32
        # map to [-pi, pi]
        x0 = angle_mod(a + 3.1415926535.F32, tau) - 3.1415926535.F32
        x2 = x0 * x0
        # Taylor: 1 - x^2/2! + x^4/4! - x^6/6!
        1.0.F32
        - x2 * 0.5.F32
        + x2 * x2 * (1.0.F32 / 24.0.F32)
        - x2 * x2 * x2 * (1.0.F32 / 720.0.F32)
    }

    sin_approx : F32 -> F32
    sin_approx = |a| cos_approx(a - 1.5707963.F32)

    angle_mod : F32, F32 -> F32
    angle_mod = |a, m| {
        if a >= 0.0.F32 {
            if a < m {
                a
            } else {
                angle_mod(a - m, m)
            }
        } else {
            angle_mod(a + m, m)
        }
    }

    default_player : Player
    default_player = {
        x: 0.0.F32,
        y: 0.0.F32,
        z: 0.0.F32,
        yaw: 0.0.F32,
        health: 100,
    }

    is_monster : U64 -> Bool
    is_monster = |kind| {
        if kind == 3004 {
            True
        } else if kind == 9 {
            True
        } else if kind == 3001 {
            True
        } else if kind == 3002 {
            True
        } else if kind == 58 {
            True
        } else {
            False
        }
    }

    is_solid_kind : U64 -> Bool
    is_solid_kind = |kind| {
        if is_monster(kind) {
            True
        } else if kind == 2035 {
            True
        } else if kind == 2028 {
            True
        } else if kind == 43 {
            True
        } else if kind == 54 {
            True
        } else if kind == 47 {
            True
        } else if kind == 48 {
            True
        } else {
            False
        }
    }

    actor_radius : U64 -> F32
    actor_radius = |kind| {
        if kind == 3002 {
            30.0.F32
        } else if kind == 58 {
            30.0.F32
        } else {
            16.0.F32
        }
    }

    thing_included : U64 -> Bool
    thing_included = |flags| {
        bit2 = (flags / 2) % 2
        bit16 = (flags / 16) % 2
        if bit2 == 1 {
            if bit16 == 0 {
                True
            } else {
                False
            }
        } else {
            False
        }
    }

    load_from_things! :
        SlicePool.Slice,
        Wad.Lump
        => Try(Model, [WadErr(Str)])
    load_from_things! = |wad, lump| {
        if lump.size % 10 != 0 {
            Err(WadErr("bad THINGS size"))
        } else {
            count = lump.size / 10
            load_things_go!(wad, lump.start, 0, count, [], default_player, False)
        }
    }

    load_things_go! :
        SlicePool.Slice,
        U64,
        U64,
        U64,
        List(Actor),
        Player,
        Bool
        => Try(Model, [WadErr(Str)])
    load_things_go! = |wad, base, i, n, actors, player, have_start| {
        if i >= n {
            if have_start {
                Ok({
                    player: player,
                    actors: actors,
                    have_start: have_start,
                })
            } else {
                Err(WadErr("missing player-one start"))
            }
        } else {
            off = base + i * 10
            tx = Wad.i16le_f32!(wad, off)?
            ty = Wad.i16le_f32!(wad, off + 2)?
            angle = Wad.i16le_f32!(wad, off + 4)?
            kind = Wad.u16le!(wad, off + 6)?
            flags = Wad.u16le!(wad, off + 8)?
            if kind == 1 {
                player2 = {
                    x: tx,
                    y: ty,
                    z: 0.0.F32,
                    yaw: angle * (3.14159265.F32 / 180.0.F32),
                    health: 100,
                }
                load_things_go!(wad, base, i + 1, n, actors, player2, True)
            } else if thing_included(flags) {
                solid = is_solid_kind(kind)
                rad = actor_radius(kind)
                actor = {
                    x: tx,
                    y: ty,
                    z: 0.0.F32,
                    kind: kind,
                    radius: rad,
                    solid: solid,
                    alive: True,
                }
                actors2 = List.append(actors, actor)
                load_things_go!(wad, base, i + 1, n, actors2, player, have_start)
            } else {
                load_things_go!(wad, base, i + 1, n, actors, player, have_start)
            }
        }
    }

    line_blocks : Map.Line -> Bool
    line_blocks = |line| {
        if line.back == 65535 {
            True
        } else if line.flags % 2 == 1 {
            True
        } else {
            False
        }
    }

    point_seg_dist2 : F32, F32, F32, F32, F32, F32 -> F32
    point_seg_dist2 = |px, py, ax, ay, bx, by| {
        abx = bx - ax
        aby = by - ay
        len2 = abx * abx + aby * aby
        t =
            if len2 < 0.001.F32 {
                0.0.F32
            } else {
                u = ((px - ax) * abx + (py - ay) * aby) / len2
                if u < 0.0.F32 {
                    0.0.F32
                } else if u > 1.0.F32 {
                    1.0.F32
                } else {
                    u
                }
            }
        qx = ax + abx * t
        qy = ay + aby * t
        dx = px - qx
        dy = py - qy
        dx * dx + dy * dy
    }

    can_stand! :
        SlicePool.Slice,
        Map.State,
        F32,
        F32,
        F32
        => Try(Bool, [WadErr(Str)])
    can_stand! = |wad, map, x, y, radius| {
        can_stand_go!(wad, map, x, y, radius, 0, map.ld_count)
    }

    can_stand_go! :
        SlicePool.Slice,
        Map.State,
        F32,
        F32,
        F32,
        U64,
        U64
        => Try(Bool, [WadErr(Str)])
    can_stand_go! = |wad, map, x, y, radius, i, n| {
        if i >= n {
            Ok(True)
        } else {
            line = Map.get_line!(wad, map, i)?
            if !line_blocks(line) {
                can_stand_go!(wad, map, x, y, radius, i + 1, n)
            } else {
                d2 = point_seg_dist2(x, y, line.ax, line.ay, line.bx, line.by)
                r = radius - 0.01.F32
                if d2 < r * r {
                    Ok(False)
                } else {
                    can_stand_go!(wad, map, x, y, radius, i + 1, n)
                }
            }
        }
    }

    with_player_pos : Model, F32, F32 -> Model
    with_player_pos = |game, x, y| {
        {
            player: {
                x: x,
                y: y,
                z: game.player.z,
                yaw: game.player.yaw,
                health: game.player.health,
            },
            actors: game.actors,
            have_start: game.have_start,
        }
    }

    slide! :
        SlicePool.Slice,
        Map.State,
        Model,
        F32,
        F32
        => Try(Model, [WadErr(Str)])
    slide! = |wad, map, game, dx, dy| {
        px = game.player.x
        py = game.player.y
        nx = px + dx
        ny = py + dy
        ok = can_stand!(wad, map, nx, ny, player_radius)?
        if ok {
            Ok(with_player_pos(game, nx, ny))
        } else {
            okx = can_stand!(wad, map, px + dx, py, player_radius)?
            oky = can_stand!(wad, map, px, py + dy, player_radius)?
            x2 = if okx { px + dx } else { px }
            y2 = if oky { py + dy } else { py }
            Ok(with_player_pos(game, x2, y2))
        }
    }

    # mini_doom: walk 170, run 260 map units/s; STEP = 1/60
    walk_speed : F32
    walk_speed = 170.0

    run_speed : F32
    run_speed = 260.0

    # forward = (cos yaw, sin yaw); right = (sin yaw, -cos yaw)
    try_forward! :
        SlicePool.Slice,
        Map.State,
        Model,
        F32
        => Try(Model, [WadErr(Str)])
    try_forward! = |wad, map, game, dist| {
        dx = cos_approx(game.player.yaw) * dist
        dy = sin_approx(game.player.yaw) * dist
        slide!(wad, map, game, dx, dy)
    }

    try_strafe! :
        SlicePool.Slice,
        Map.State,
        Model,
        F32
        => Try(Model, [WadErr(Str)])
    try_strafe! = |wad, map, game, dist| {
        # right * dist
        dx = sin_approx(game.player.yaw) * dist
        dy = (0.0.F32 - cos_approx(game.player.yaw)) * dist
        slide!(wad, map, game, dx, dy)
    }
}
