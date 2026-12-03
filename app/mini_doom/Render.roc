import pf.Gfx
import pf.SlicePool
import Map
import Game

Render := {}.
{
    scr_w : F32
    scr_w = 640.0

    scr_h : F32
    scr_h = 400.0

    # ray count (each column drawn 2px wide)
    rays : U64
    rays = 320

    fov : F32
    fov = 1.0471975.F32 # ~60°

    frame! :
        U64,
        SlicePool.Slice,
        Map.State,
        Game.Model
        => Try({}, [GfxErr(Str), WadErr(Str)])
    frame! = |win, wad, map, game| {
        Gfx.clear!(win, 0.35.F32, 0.45.F32, 0.55.F32, 1.0.F32)
            .map_err(|GfxErr(e)| GfxErr(e))?

        # floor band
        Gfx.draw_rect!(
            win,
            0.0.F32,
            scr_h * 0.5.F32,
            scr_w,
            scr_h * 0.5.F32,
            0.22.F32,
            0.20.F32,
            0.18.F32,
            1.0.F32,
        )
            .map_err(|GfxErr(e)| GfxErr(e))?

        draw_columns!(win, wad, map, game, 0)?
        Ok({})
    }

    draw_columns! :
        U64,
        SlicePool.Slice,
        Map.State,
        Game.Model,
        U64
        => Try({}, [GfxErr(Str), WadErr(Str)])
    draw_columns! = |win, wad, map, game, col| {
        if col >= rays {
            Ok({})
        } else {
            # cam_x in [-1, 1]
            cam_x = (2.0.F32 * col.to_f32() / rays.to_f32()) - 1.0.F32
            ray_ang = game.player.yaw + cam_x * (fov * 0.5.F32)
            hit = cast_ray!(wad, map, game, ray_ang)?
            match hit {
                None => draw_columns!(win, wad, map, game, col + 1)
                Some({ dist, shade }) => {
                    # fisheye correction
                    rel = ray_ang - game.player.yaw
                    perp = dist * Game.cos_approx(rel)
                    min_d = 1.0.F32
                    d =
                        if perp < min_d {
                            min_d
                        } else {
                            perp
                        }
                    wall_h = (scr_h * 0.9.F32 * 160.0.F32) / d
                    top = (scr_h - wall_h) * 0.5.F32
                    g = shade
                    x = col.to_f32() * 2.0.F32
                    Gfx.draw_rect!(
                        win,
                        x,
                        top,
                        2.0.F32,
                        wall_h,
                        g,
                        g * 0.92.F32,
                        g * 0.85.F32,
                        1.0.F32,
                    )
                        .map_err(|GfxErr(e)| GfxErr(e))?
                    draw_columns!(win, wad, map, game, col + 1)
                }
            }
        }
    }

    draw_actors! :
        U64,
        Game.Model,
        U64
        => Try({}, [GfxErr(Str)])
    draw_actors! = |win, game, i| {
        if i >= List.len(game.actors) {
            Ok({})
        } else {
            match List.get(game.actors, i) {
                Err(_) => Ok({})
                Ok(a) => {
                    if !a.alive {
                        draw_actors!(win, game, i + 1)
                    } else {
                        # camera space
                        dx = a.x - game.player.x
                        dy = a.y - game.player.y
                        # rotate by -yaw
                        ca = Game.cos_approx(0.0.F32 - game.player.yaw)
                        sa = Game.sin_approx(0.0.F32 - game.player.yaw)
                        fwd = dx * ca - dy * sa
                        side = dx * sa + dy * ca
                        if fwd <= 1.0.F32 {
                            draw_actors!(win, game, i + 1)
                        } else {
                            # 60° FOV → focal ~ 1/tan(fov/2)
                            focal = scr_w * 0.5.F32 / 0.57735027.F32
                            sx = scr_w * 0.5.F32 + (side / fwd) * focal
                            spr_h = (scr_h * 80.0.F32) / fwd
                            spr_w = spr_h * 0.5.F32
                            top = (scr_h - spr_h) * 0.5.F32
                            Gfx.draw_rect!(
                                win,
                                sx - spr_w * 0.5.F32,
                                top,
                                spr_w,
                                spr_h,
                                0.85.F32,
                                0.35.F32,
                                0.25.F32,
                                1.0.F32,
                            )
                                .map_err(|GfxErr(e)| GfxErr(e))?
                            draw_actors!(win, game, i + 1)
                        }
                    }
                }
            }
        }
    }

    cast_ray! :
        SlicePool.Slice,
        Map.State,
        Game.Model,
        F32
        => Try([Some({ dist: F32, shade: F32 }), None], [WadErr(Str)])
    cast_ray! = |wad, map, game, ang| {
        dx = Game.cos_approx(ang)
        dy = Game.sin_approx(ang)
        max_d = 4000.0.F32
        cast_ray_go!(
            wad,
            map,
            game.player.x,
            game.player.y,
            dx,
            dy,
            max_d,
            0,
            map.ld_count,
            max_d,
            0.0.F32,
        )
    }

    cast_ray_go! :
        SlicePool.Slice,
        Map.State,
        F32,
        F32,
        F32,
        F32,
        F32,
        U64,
        U64,
        F32,
        F32
        => Try([Some({ dist: F32, shade: F32 }), None], [WadErr(Str)])
    cast_ray_go! = |wad, map, px, py, dx, dy, max_d, i, n, best_d, best_shade| {
        if i >= n {
            if best_d >= max_d {
                Ok(None)
            } else {
                Ok(Some({ dist: best_d, shade: best_shade }))
            }
        } else {
            line = Map.get_line!(wad, map, i)?
            if !line_is_solid(line) {
                cast_ray_go!(wad, map, px, py, dx, dy, max_d, i + 1, n, best_d, best_shade)
            } else {
                match ray_seg_hit(px, py, dx, dy, max_d, line.ax, line.ay, line.bx, line.by) {
                    None =>
                        cast_ray_go!(wad, map, px, py, dx, dy, max_d, i + 1, n, best_d, best_shade)
                    Some(dist) => {
                        if dist < best_d {
                            if dist > 0.5.F32 {
                                shade = 1.0.F32 - (dist / max_d)
                                if shade < 0.15.F32 {
                                    cast_ray_go!(wad, map, px, py, dx, dy, max_d, i + 1, n, dist, 0.15.F32)
                                } else {
                                    cast_ray_go!(wad, map, px, py, dx, dy, max_d, i + 1, n, dist, shade)
                                }
                            } else {
                                cast_ray_go!(wad, map, px, py, dx, dy, max_d, i + 1, n, best_d, best_shade)
                            }
                        } else {
                            cast_ray_go!(wad, map, px, py, dx, dy, max_d, i + 1, n, best_d, best_shade)
                        }
                    }
                }
            }
        }
    }

    line_is_solid : Map.Line -> Bool
    line_is_solid = |line| {
        if line.back == 65535 {
            True
        } else if line.flags % 2 == 1 {
            True
        } else {
            False
        }
    }

    ray_seg_hit :
        F32, F32, F32, F32, F32, F32, F32, F32, F32
        -> [Some(F32), None]
    ray_seg_hit = |px, py, dx, dy, max_d, ax, ay, bx, by| {
        ex = px + dx * max_d
        ey = py + dy * max_d
        match seg_intersect(px, py, ex, ey, ax, ay, bx, by) {
            None => None
            Some(t) => {
                if t > 0.0001.F32 {
                    if t <= 1.0.F32 {
                        Some(t * max_d)
                    } else {
                        None
                    }
                } else {
                    None
                }
            }
        }
    }

    seg_intersect :
        F32, F32, F32, F32, F32, F32, F32, F32
        -> [Some(F32), None]
    seg_intersect = |ax, ay, bx, by, cx, cy, dx, dy| {
        abx = bx - ax
        aby = by - ay
        cdx = dx - cx
        cdy = dy - cy
        den = abx * cdy - aby * cdx
        if near_zero(den) {
            None
        } else {
            acx = cx - ax
            acy = cy - ay
            t = (acx * cdy - acy * cdx) / den
            u = (acx * aby - acy * abx) / den
            if t >= 0.0.F32 {
                if t <= 1.0.F32 {
                    if u >= 0.0.F32 {
                        if u <= 1.0.F32 {
                            Some(t)
                        } else {
                            None
                        }
                    } else {
                        None
                    }
                } else {
                    None
                }
            } else {
                None
            }
        }
    }

    near_zero : F32 -> Bool
    near_zero = |den| {
        if den < 0.0001.F32 {
            if den > -0.0001.F32 {
                True
            } else {
                False
            }
        } else {
            False
        }
    }
}
