import Host

## Thin wrappers over Host gfx. No game logic.
##
## Builtin pipelines (gfx_pipeline_builtin!):
##   1 = color2d  — RectVert: pos2, uv2, rect4, color4  (stride 48)
##   2 = texture2d — pos2, uv2, color4                 (stride 32)
##   3 = texture3d — pos3, uv2, rect4, light           (stride 40)
##
## Pass order:
##   buffer/texture updates outside pass
##   begin_pass → viewport → bind_* → uniforms → draw → end_pass
##   present! may end a pending convenience rect batch

Gfx := {}.
{
    GfxEvent : Host.GfxEvent

    pipeline_color_2d : U64
    pipeline_color_2d = 1

    pipeline_texture_2d : U64
    pipeline_texture_2d = 2

    pipeline_texture_3d : U64
    pipeline_texture_3d = 3

    init! : Str, I32, I32 => Try(U64, [GfxErr(Str)])
    init! = |title, w, h| Host.gfx_init!(title, w, h)

    shutdown! : U64 => Try({}, [GfxErr(Str)])
    shutdown! = |win| Host.gfx_shutdown!(win)

    frame! : U64 => Try(Bool, [GfxErr(Str)])
    frame! = |win| Host.gfx_frame!(win)

    poll! : U64 => Try(Host.GfxEvent, [GfxErr(Str)])
    poll! = |win| Host.gfx_poll!(win)

    clear! : U64, F32, F32, F32, F32 => Try({}, [GfxErr(Str)])
    clear! = |win, r, g, b, a| Host.gfx_clear!(win, r, g, b, a)

    present! : U64 => Try({}, [GfxErr(Str)])
    present! = |win| Host.gfx_present!(win)

    window_size! : U64 => Try({ width: I32, height: I32 }, [GfxErr(Str)])
    window_size! = |win| Host.gfx_window_size!(win)

    set_title! : U64, Str => Try({}, [GfxErr(Str)])
    set_title! = |win, title| Host.gfx_set_title!(win, title)

    draw_rect! : U64, F32, F32, F32, F32, F32, F32, F32, F32 => Try({}, [GfxErr(Str)])
    draw_rect! = |win, x, y, w, h, r, g, b, a|
        Host.gfx_draw_rect!(win, x, y, w, h, r, g, b, a)

    key_down! : U64, Str => Try(Bool, [GfxErr(Str)])
    key_down! = |win, name| Host.gfx_key_down!(win, name)

    key_pressed! : U64, Str => Try(Bool, [GfxErr(Str)])
    key_pressed! = |win, name| Host.gfx_key_pressed!(win, name)

    mouse_delta! : U64 => Try({ dx: F32, dy: F32 }, [GfxErr(Str)])
    mouse_delta! = |win| Host.gfx_mouse_delta!(win)

    mouse_pos! : U64 => Try({ x: F32, y: F32 }, [GfxErr(Str)])
    mouse_pos! = |win| Host.gfx_mouse_pos!(win)

    mouse_down! : U64, I32 => Try(Bool, [GfxErr(Str)])
    mouse_down! = |win, btn| Host.gfx_mouse_down!(win, btn)

    set_mouse_relative! : U64, Bool => Try({}, [GfxErr(Str)])
    set_mouse_relative! = |win, on| Host.gfx_set_mouse_relative!(win, on)

    set_cursor_visible! : U64, Bool => Try({}, [GfxErr(Str)])
    set_cursor_visible! = |win, v| Host.gfx_set_cursor_visible!(win, v)

    delta_time! : U64 => Try(F64, [GfxErr(Str)])
    delta_time! = |win| Host.gfx_delta_time!(win)

    texture_create! : I32, I32 => Try(U64, [GfxErr(Str)])
    texture_create! = |w, h| Host.gfx_texture_create!(w, h)

    texture_destroy! : U64 => Try({}, [GfxErr(Str)])
    texture_destroy! = |tex| Host.gfx_texture_destroy!(tex)

    texture_upload_rgba! : U64, List(U8) => Try({}, [GfxErr(Str)])
    texture_upload_rgba! = |tex, rgba| Host.gfx_texture_upload_rgba!(tex, rgba)

    draw_textured_quad! :
        U64, F32, F32, F32, F32, U64, F32, F32, F32, F32
        => Try({}, [GfxErr(Str)])
    draw_textured_quad! = |win, x, y, w, h, tex, u0, v0, u1, v1|
        Host.gfx_draw_textured_quad!(win, x, y, w, h, tex, u0, v0, u1, v1)

    sampler_nearest_clamp! : {} => Try(U64, [GfxErr(Str)])
    sampler_nearest_clamp! = |{}| Host.gfx_sampler_nearest_clamp!({})

    buffer_create! : U64 => Try(U64, [GfxErr(Str)])
    buffer_create! = |cap| Host.gfx_buffer_create!(cap)

    buffer_destroy! : U64 => Try({}, [GfxErr(Str)])
    buffer_destroy! = |buf| Host.gfx_buffer_destroy!(buf)

    buffer_update! : U64, List(U8) => Try({}, [GfxErr(Str)])
    buffer_update! = |buf, bytes| Host.gfx_buffer_update!(buf, bytes)

    pipeline_builtin! : U64 => Try(U64, [GfxErr(Str)])
    pipeline_builtin! = |id| Host.gfx_pipeline_builtin!(id)

    begin_pass! : U64, F32, F32, F32, F32 => Try({}, [GfxErr(Str)])
    begin_pass! = |win, r, g, b, a| Host.gfx_begin_pass!(win, r, g, b, a)

    end_pass! : U64 => Try({}, [GfxErr(Str)])
    end_pass! = |win| Host.gfx_end_pass!(win)

    viewport! : U64, F32, F32, F32, F32 => Try({}, [GfxErr(Str)])
    viewport! = |win, x, y, w, h| Host.gfx_viewport!(win, x, y, w, h)

    bind_pipeline! : U64, U64 => Try({}, [GfxErr(Str)])
    bind_pipeline! = |win, pipe| Host.gfx_bind_pipeline!(win, pipe)

    bind_texture! : U64, U64, U64, U64 => Try({}, [GfxErr(Str)])
    bind_texture! = |win, slot, tex, samp| Host.gfx_bind_texture!(win, slot, tex, samp)

    bind_vertex_buffer! : U64, U64 => Try({}, [GfxErr(Str)])
    bind_vertex_buffer! = |win, buf| Host.gfx_bind_vertex_buffer!(win, buf)

    uniforms! : U64, U64, List(U8) => Try({}, [GfxErr(Str)])
    uniforms! = |win, slot, bytes| Host.gfx_uniforms!(win, slot, bytes)

    draw! : U64, U64 => Try({}, [GfxErr(Str)])
    draw! = |win, n| Host.gfx_draw!(win, n)

    f32_bits! : F32 => Try(U64, [GfxErr(Str)])
    f32_bits! = |x| Host.gfx_f32_bits!(x)
}
