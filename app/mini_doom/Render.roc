import pf.Gfx
import pf.SlicePool
import Map
import Game
import Mat

Render := {}.
{
    scr_w : F32
    scr_w = 640.0

    scr_h : F32
    scr_h = 400.0

    wall_h : F32
    wall_h = 72.0

    eye_h : F32
    eye_h = 41.0

    # True = fixed smoke quad (diagnose GPU). False = WAD walls + player camera.
    use_smoke : Bool
    use_smoke = True

    Gpu : {
        tex : U64,
        samp : U64,
        buf : U64,
        pipe : U64,
        nverts : U64,
        ready : Bool,
    }

    init_gpu! :
        U64,
        SlicePool.Slice,
        Map.State
        => Try(Gpu, [GfxErr(Str), WadErr(Str)])
    init_gpu! = |_win, wad, map| {
        tex =
            Gfx.texture_create!(1, 1)
                .map_err(|GfxErr(e)| GfxErr(e))?
        px = [220, 220, 230, 255]
        Gfx.texture_upload_rgba!(tex, px)
            .map_err(|GfxErr(e)| GfxErr(e))?
        samp =
            Gfx.sampler_nearest_clamp!({})
                .map_err(|GfxErr(e)| GfxErr(e))?
        buf =
            Gfx.buffer_create!(8 * 1024 * 1024)
                .map_err(|GfxErr(e)| GfxErr(e))?
        pipe =
            Gfx.pipeline_builtin!(Gfx.pipeline_texture_3d)
                .map_err(|GfxErr(e)| GfxErr(e))?

        verts =
            if use_smoke {
                smoke_mesh_bytes({})
            } else {
                build_walls!(wad, map, 0, map.ld_count, [])?
            }
        nverts = List.len(verts) / 40

        Gfx.buffer_update!(buf, verts)
            .map_err(|GfxErr(e)| GfxErr(e))?

        Ok({
            tex: tex,
            samp: samp,
            buf: buf,
            pipe: pipe,
            nverts: nverts,
            ready: True,
        })
    }

    frame! :
        U64,
        Gpu,
        Game.Model
        => Try({}, [GfxErr(Str)])
        frame! = |win, _gpu, _game| {
            Gfx.begin_pass!(win, 0.0.F32, 0.0.F32, 0.0.F32, 1.0.F32)
                .map_err(|GfxErr(e)| GfxErr(e))?

            Gfx.draw_rect!(
                win,
                100.0.F32, 100.0.F32,
                300.0.F32, 200.0.F32,
                1.0.F32, 0.0.F32, 0.0.F32, 1.0.F32,
            )
                .map_err(|GfxErr(e)| GfxErr(e))?

            Gfx.end_pass!(win)
                .map_err(|GfxErr(e)| GfxErr(e))?

            Ok({})
        }
#     frame! = |win, gpu, game| {
#         Gfx.begin_pass!(win, 1.0.F32, 0.0.F32, 1.0.F32, 1.0.F32)
#         #Gfx.begin_pass!(win, 0.35.F32, 0.45.F32, 0.55.F32, 1.0.F32)
#             .map_err(|GfxErr(e)| GfxErr(e))?
#         Gfx.viewport!(win, 0.0.F32, 0.0.F32, scr_w, scr_h)
#             .map_err(|GfxErr(e)| GfxErr(e))?
#         Gfx.bind_pipeline!(win, gpu.pipe)
#             .map_err(|GfxErr(e)| GfxErr(e))?
#         Gfx.bind_texture!(win, 0, gpu.tex, gpu.samp)
#             .map_err(|GfxErr(e)| GfxErr(e))?
#         Gfx.bind_vertex_buffer!(win, gpu.buf)
#             .map_err(|GfxErr(e)| GfxErr(e))?
#
#             ubo =
#                 if use_smoke {
#                     Mat.pack_camera_ubo!(
#                         0.0.F32, 40.0.F32, 200.0.F32,
#                         0.0.F32, 40.0.F32, 0.0.F32,
#                         0.0.F32, 1.0.F32, 0.0.F32,
#                         1.1.F32,
#                         scr_w / scr_h,
#                         0.1.F32,
#                         12000.0.F32,
#                     )?
#                 } else {
#                     ex = game.player.x
#                     ey = game.player.z + eye_h
#                     ez = 0.0.F32 - game.player.y
#                     ax = ex + Game.cos_approx(game.player.yaw)
#                     ay = ey
#                     az = ez - Game.sin_approx(game.player.yaw)
#
#                     Mat.pack_camera_ubo!(
#                         ex, ey, ez,
#                         ax, ay, az,
#                         0.0.F32, 1.0.F32, 0.0.F32,
#                         1.1.F32,
#                         scr_w / scr_h,
#                         0.1.F32,
#                         12000.0.F32,
#                     )?
#                 }
#
#         Gfx.uniforms!(win, 0, ubo)
#             .map_err(|GfxErr(e)| GfxErr(e))?
#
#         Gfx.draw!(win, gpu.nverts)
#             .map_err(|GfxErr(e)| GfxErr(e))?
#         Gfx.end_pass!(win)
#             .map_err(|GfxErr(e)| GfxErr(e))?
#         Ok({})
#     }

    # ---- smoke: raw IEEE754 LE (no Mat) ----
    # f32 LE helpers for constants we need
    le0 : List(U8)
    le0 = [0, 0, 0, 0] # 0.0

    le1 : List(U8)
    le1 = [0, 0, 128, 63] # 1.0

    le40 : List(U8)
    le40 = [0, 0, 32, 66] # 40.0

    le50 : List(U8)
    le50 = [0, 0, 72, 66] # 50.0

    le80 : List(U8)
    le80 = [0, 0, 160, 66] # 80.0

    le200 : List(U8)
    le200 = [0, 0, 72, 67] # 200.0

    le_neg50 : List(U8)
    le_neg50 = [0, 0, 72, 194] # -50.0

    le_neg200 : List(U8)
    le_neg200 = [0, 0, 72, 195] # -200.0 (unused)

    le110 : List(U8)
    le110 = [154, 153, 140, 63] # ~1.1

    le_aspect : List(U8)
    le_aspect = [0, 0, 192, 63] # 1.5 = 640/400? actually 1.6; use 1.5 approx
    # 640/400 = 1.6 → 0x3FCCCCCD = [205, 204, 204, 63]
    le_aspect16 : List(U8)
    le_aspect16 = [205, 204, 204, 63]

    le_znear : List(U8)
    le_znear = [205, 204, 76, 61] # 0.1 approx 0x3DCCCCCD

    le_zfar : List(U8)
    le_zfar = [0, 64, 28, 70] # 10000? use 12000: 0x463B8000 = [0, 128, 59, 70]
    le12000 : List(U8)
    le12000 = [0, 128, 59, 70]

    # one vertex: pos3 uv2 rect4 light = 10 f32
    smoke_vert : List(U8), List(U8), List(U8), List(U8), List(U8) -> List(U8)
    smoke_vert = |px, py, pz, u, v| {
        List.concat(
            px,
            List.concat(
                py,
                List.concat(
                    pz,
                    List.concat(
                        u,
                        List.concat(
                            v,
                            List.concat(
                                le0,
                                List.concat(
                                    le0,
                                    List.concat(le1, List.concat(le1, le1)),
                                ),
                            ),
                        ),
                    ),
                ),
            ),
        )
    }

    smoke_mesh_bytes : {} -> List(U8)
    smoke_mesh_bytes = |{}| {
        # Quad on X/Y plane at z=0, size 100 x 80, centered near origin
        # Camera at (0,40,200) looking at (0,40,0) → should see it
        v00 = smoke_vert(le_neg50, le0, le0, le0, le1)
        v10 = smoke_vert(le50, le0, le0, le1, le1)
        v11 = smoke_vert(le50, le80, le0, le1, le0)
        v01 = smoke_vert(le_neg50, le80, le0, le0, le0)
        t0 = List.concat(v00, List.concat(v11, v10))
        t1 = List.concat(v00, List.concat(v01, v11))
        List.concat(t0, t1)

        # v0 = smoke_vert(le_neg200, le_neg50, le0, le0, le1)
        # v1 = smoke_vert(le200, le_neg50, le0, le1, le1)
        # v2 = smoke_vert(le0, le200, le0, le0, le0)
        #List.concat(v0, List.concat(v2, v1))
    }

    # at(3) up(3) fovy aspect znear zfar pad(6) eye(4)
    smoke_camera_ubo_bytes : {} -> List(U8)
    smoke_camera_ubo_bytes = |{}| {
        # at = (0, 40, 0)
        at = List.concat(le0, List.concat(le40, le0))
        # up = (0, 1, 0)
        up = List.concat(le0, List.concat(le1, le0))
        mid = List.concat(
            le110,
            List.concat(
                le_aspect16,
                List.concat(le_znear, le12000),
            ),
        )
        pad = List.concat(
            le0,
            List.concat(
                le0,
                List.concat(
                    le0,
                    List.concat(le0, List.concat(le0, le0)),
                ),
            ),
        )
        # eye = (0, 40, 200)
        eye = List.concat(le0, List.concat(le40, List.concat(le200, le0)))
        List.concat(at, List.concat(up, List.concat(mid, List.concat(pad, eye))))
    }

    # ---- WAD walls (used when use_smoke = False) ----

    build_walls! :
        SlicePool.Slice,
        Map.State,
        U64,
        U64,
        List(U8)
        => Try(List(U8), [WadErr(Str), GfxErr(Str)])
    build_walls! = |wad, map, i, n, acc| {
        if i >= n {
            Ok(acc)
        } else {
            line = Map.get_line!(wad, map, i)?
            if !line_solid(line) {
                build_walls!(wad, map, i + 1, n, acc)
            } else {
                acc2 = push_wall_quad!(acc, line.ax, line.ay, line.bx, line.by, wall_h)?
                build_walls!(wad, map, i + 1, n, acc2)
            }
        }
    }

    line_solid : Map.Line -> Bool
    line_solid = |line| {
        if line.back == 65535 {
            True
        } else if line.flags % 2 == 1 {
            True
        } else {
            False
        }
    }

    push_wall_quad! :
        List(U8), F32, F32, F32, F32, F32
        => Try(List(U8), [GfxErr(Str)])
    push_wall_quad! = |acc, ax, ay, bx, by, h| {
        x0 = ax
        z0 = 0.0.F32 - ay
        x1 = bx
        z1 = 0.0.F32 - by
        y0 = 0.0.F32
        y1 = h
        light = 1.0.F32
        v00 = pack_vert!(x0, y0, z0, 0.0.F32, 1.0.F32, 0.0.F32, 0.0.F32, 1.0.F32, 1.0.F32, light)?
        v10 = pack_vert!(x1, y0, z1, 1.0.F32, 1.0.F32, 0.0.F32, 0.0.F32, 1.0.F32, 1.0.F32, light)?
        v11 = pack_vert!(x1, y1, z1, 1.0.F32, 0.0.F32, 0.0.F32, 0.0.F32, 1.0.F32, 1.0.F32, light)?
        v01 = pack_vert!(x0, y1, z0, 0.0.F32, 0.0.F32, 0.0.F32, 0.0.F32, 1.0.F32, 1.0.F32, light)?
        a1 = List.concat(acc, v00)
        a2 = List.concat(a1, v10)
        a3 = List.concat(a2, v11)
        a4 = List.concat(a3, v00)
        a5 = List.concat(a4, v11)
        Ok(List.concat(a5, v01))
    }

    pack_vert! :
        F32, F32, F32, F32, F32, F32, F32, F32, F32, F32
        => Try(List(U8), [GfxErr(Str)])
    pack_vert! = |px, py, pz, u, v, rx, ry, rw, rh, light| {
        a0 = Mat.append_f32!([], px)?
        a1 = Mat.append_f32!(a0, py)?
        a2 = Mat.append_f32!(a1, pz)?
        a3 = Mat.append_f32!(a2, u)?
        a4 = Mat.append_f32!(a3, v)?
        a5 = Mat.append_f32!(a4, rx)?
        a6 = Mat.append_f32!(a5, ry)?
        a7 = Mat.append_f32!(a6, rw)?
        a8 = Mat.append_f32!(a7, rh)?
        Mat.append_f32!(a8, light)
    }
}
