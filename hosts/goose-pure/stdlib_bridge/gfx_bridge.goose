// Thin Roc ↔ Goose gfx bridge.
// Platform primitives only: window, frame, clear, present, solid rects,
// and texture hooks. No application/game logic.
import gfx;

var gfx_open = false;
var gfx_w: i32 = 640;
var gfx_h: i32 = 400;
var in_pass = false;
var frame_live = false;

var clear_r: f32 = 0.0;
var clear_g: f32 = 0.0;
var clear_b: f32 = 0.0;
var clear_a: f32 = 1.0;

// Generic solid-color quad batch for draw_rect! (any 2D app).
struct RectVert {
    pos: float2,
    uv: float2,
    rectangle: float4,
    color: float4,
}

var rect_verts: RectVert[>..] = [];
let RECT_MAX: i64 = 65536;

var rect_pipeline: gfx::Pipeline = gfx::Pipeline { id: 0 };
var rect_buffer: gfx::Buffer = gfx::Buffer { id: 0 };
var white_tex: gfx::Texture = gfx::Texture { id: 0 };
var white_sampler: gfx::Sampler = gfx::Sampler { id: 0 };
var gpu_ready = false;

// Solid-color 2D pipeline (not app-specific; samples a 1×1 white texel).
let rect_vs = """
    layout(location = 0) in vec2 a_pos;
    layout(location = 1) in vec2 a_uv;
    layout(location = 2) in vec4 a_rectangle;
    layout(location = 3) in vec4 a_color;
    layout(set = 1, binding = 0) uniform Canvas { vec4 screen; };
    layout(location = 0) out vec2 uv;
    layout(location = 1) flat out vec4 rectangle;
    layout(location = 2) out vec4 color;
    void main() {
        uv = a_uv;
        rectangle = a_rectangle;
        color = a_color;
        gl_Position = vec4(
            a_pos.x / screen.x * 2.0 - 1.0,
            1.0 - a_pos.y / screen.y * 2.0,
            0.0, 1.0);
    }
""";

let rect_fs = """
    layout(location = 0) in vec2 uv;
    layout(location = 1) flat in vec4 rectangle;
    layout(location = 2) in vec4 color;
    layout(set = 2, binding = 0) uniform sampler2D atlas;
    layout(location = 0) out vec4 result;
    void main() {
        vec2 texel = rectangle.xy
            + clamp(floor(uv * rectangle.zw), vec2(0.0), rectangle.zw - 1.0)
            + 0.5;
        result = texture(atlas, texel / vec2(1.0, 1.0)) * color;
    }
""";

fn end_pass_if_needed() {
    if in_pass {
        gfx::end_pass();
        in_pass = false;
    }
}

fn ensure_gpu() -> bool {
    if gpu_ready { return true; }

    rect_pipeline = gfx::pipeline(
        embed_shader("vert", rect_vs),
        embed_shader("frag", rect_fs),
        gfx::PipelineDesc { blend: gfx::BLEND_ALPHA },
    );
    if rect_pipeline.id == 0 { return false; }

    white_tex = gfx::texture2d(1, 1);
    if white_tex.id == 0 { return false; }
    var white_px: u8[4] = [255, 255, 255, 255];
    if !gfx::update_texture(white_tex, white_px) { return false; }

    white_sampler = gfx::sampler(gfx::NEAREST, gfx::CLAMP);
    if white_sampler.id == 0 { return false; }

    gpu_ready = true;
    true
}

fn push_rect(x: f32, y: f32, w: f32, h: f32, r: f32, g: f32, b: f32, a: f32) {
    if rect_verts.len + 6 > RECT_MAX { return; }
    let x0 = x;
    let y0 = y;
    let x1 = x + w;
    let y1 = y + h;
    let col = float4 { r, g, b, a };
    let rect = float4 { 0.0, 0.0, 1.0, 1.0 };
    let uv00 = float2 { 0.0, 0.0 };
    let uv10 = float2 { 1.0, 0.0 };
    let uv11 = float2 { 1.0, 1.0 };
    let uv01 = float2 { 0.0, 1.0 };
    rect_verts.push(RectVert { float2 { x0, y0 }, uv00, rect, col });
    rect_verts.push(RectVert { float2 { x1, y0 }, uv10, rect, col });
    rect_verts.push(RectVert { float2 { x0, y1 }, uv01, rect, col });
    rect_verts.push(RectVert { float2 { x1, y0 }, uv10, rect, col });
    rect_verts.push(RectVert { float2 { x1, y1 }, uv11, rect, col });
    rect_verts.push(RectVert { float2 { x0, y1 }, uv01, rect, col });
}

fn upload_rect_buffer() -> bool {
    let n = rect_verts.len;
    if n < 6 { return true; }
    let bytes = bytes_of(rect_verts);
    var cap = bytes.len * 2;
    if cap < 4096 { cap = 4096; }
    if rect_buffer.id == 0 || gfx::buffer_size(rect_buffer) < bytes.len {
        if rect_buffer.id != 0 { gfx::release(rect_buffer); }
        rect_buffer = gfx::buffer(gfx::BUFFER_VERTEX, cap, bytes);
        if rect_buffer.id == 0 { return false; }
    } else {
        if !gfx::update_buffer(rect_buffer, bytes) { return false; }
    }
    true
}

// ---- result packers ----

fn unit_ok() -> HostGfxShutdownResult {
    HostGfxShutdownResult {
        p0: 0, p1: 0, p2: 0, tag: 1,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    }
}

fn unit_err(msg: const u8[:]) -> HostGfxShutdownResult {
    let s = bytes_to_rocstr(msg);
    HostGfxShutdownResult {
        p0: s.bytes, p1: s.cap, p2: s.len, tag: 0,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    }
}

fn init_ok(handle: u64) -> HostGfxInitResult {
    HostGfxInitResult {
        p0: handle, p1: 0, p2: 0, tag: 1,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    }
}

fn init_err(msg: const u8[:]) -> HostGfxInitResult {
    let s = bytes_to_rocstr(msg);
    HostGfxInitResult {
        p0: s.bytes, p1: s.cap, p2: s.len, tag: 0,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    }
}

fn frame_bool_ok(v: bool) -> HostGfxFrameResult {
    HostGfxFrameResult {
        p0: if v { 1 } else { 0 }, p1: 0, p2: 0, tag: 1,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    }
}

fn frame_bool_err(msg: const u8[:]) -> HostGfxFrameResult {
    let s = bytes_to_rocstr(msg);
    HostGfxFrameResult {
        p0: s.bytes, p1: s.cap, p2: s.len, tag: 0,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    }
}

fn poll_ok_none() -> HostGfxPollResult {
    HostGfxPollResult {
        p0: 0, p1: 0, p2: 0, p3: 5, tag: 1,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    }
}

fn poll_err(msg: const u8[:]) -> HostGfxPollResult {
    let s = bytes_to_rocstr(msg);
    HostGfxPollResult {
        p0: s.bytes, p1: s.cap, p2: s.len, p3: 0, tag: 0,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    }
}

fn window_size_ok(w: i32, h: i32) -> HostGfxWindowSizeResult {
    let bits = (h as u64) & 0xffffffff | (((w as u64) & 0xffffffff) << 32);
    HostGfxWindowSizeResult {
        p0: bits, p1: 0, p2: 0, tag: 1,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    }
}

fn window_size_err(msg: const u8[:]) -> HostGfxWindowSizeResult {
    let s = bytes_to_rocstr(msg);
    HostGfxWindowSizeResult {
        p0: s.bytes, p1: s.cap, p2: s.len, tag: 0,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    }
}

fn mouse_pos_ok(x: f32, y: f32) -> HostGfxMousePosResult {
    let xb = f32_bits(x);
    let yb = f32_bits(y);
    HostGfxMousePosResult {
        p0: (xb & 0xffffffff) | (yb << 32), p1: 0, p2: 0, tag: 1,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    }
}

fn mouse_pos_err(msg: const u8[:]) -> HostGfxMousePosResult {
    let s = bytes_to_rocstr(msg);
    HostGfxMousePosResult {
        p0: s.bytes, p1: s.cap, p2: s.len, tag: 0,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    }
}

fn mouse_delta_ok(dx: f32, dy: f32) -> HostGfxMouseDeltaResult {
    let xb = f32_bits(dx);
    let yb = f32_bits(dy);
    HostGfxMouseDeltaResult {
        p0: (xb & 0xffffffff) | (yb << 32), p1: 0, p2: 0, tag: 1,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    }
}

fn mouse_delta_err(msg: const u8[:]) -> HostGfxMouseDeltaResult {
    let s = bytes_to_rocstr(msg);
    HostGfxMouseDeltaResult {
        p0: s.bytes, p1: s.cap, p2: s.len, tag: 0,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    }
}

fn delta_time_ok(v: f64) -> HostGfxDeltaTimeResult {
    HostGfxDeltaTimeResult {
        p0: f64_bits(v), p1: 0, p2: 0, tag: 1,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    }
}

fn delta_time_err(msg: const u8[:]) -> HostGfxDeltaTimeResult {
    let s = bytes_to_rocstr(msg);
    HostGfxDeltaTimeResult {
        p0: s.bytes, p1: s.cap, p2: s.len, tag: 0,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    }
}

// ---- hosted effects ----

fn impl_roc_gfx_init(title: RocStr, w: i32, h: i32) -> HostGfxInitResult {
    if gfx_open { return init_err("gfx already open"); }
    let t = rocstr_to_bytes(title);
    if !gfx::open(t, w, h) {
        return init_err("gfx::open failed");
    }
    gfx_open = true;
    gfx_w = w;
    gfx_h = h;
    in_pass = false;
    frame_live = false;
    rect_verts.resize(0);
    gpu_ready = false;
    // Texture/pipeline setup must be outside any render pass.
    if !ensure_gpu() {
        gfx::close();
        gfx_open = false;
        return init_err("gfx gpu setup failed");
    }
    init_ok(1)
}

fn impl_roc_gfx_shutdown(win: u64) -> HostGfxShutdownResult {
    let _ = win;
    if !gfx_open { return unit_ok(); }
    end_pass_if_needed();
    if rect_buffer.id != 0 {
        gfx::release(rect_buffer);
        rect_buffer = gfx::Buffer { id: 0 };
    }
    if white_tex.id != 0 {
        gfx::release(white_tex);
        white_tex = gfx::Texture { id: 0 };
    }
    if white_sampler.id != 0 {
        gfx::release(white_sampler);
        white_sampler = gfx::Sampler { id: 0 };
    }
    if rect_pipeline.id != 0 {
        gfx::release(rect_pipeline);
        rect_pipeline = gfx::Pipeline { id: 0 };
    }
    gpu_ready = false;
    gfx::close();
    gfx_open = false;
    frame_live = false;
    rect_verts.resize(0);
    unit_ok()
}

fn impl_roc_gfx_frame(win: u64) -> HostGfxFrameResult {
    let _ = win;
    if !gfx_open { return frame_bool_err("gfx not open"); }
    end_pass_if_needed();
    frame_live = false;
    if !gfx::frame() { return frame_bool_ok(false); }
    frame_live = true;
    frame_bool_ok(true)
}

fn impl_roc_gfx_poll(win: u64) -> HostGfxPollResult {
    let _ = win;
    if !gfx_open { return poll_err("gfx not open"); }
    poll_ok_none()
}

fn impl_roc_gfx_clear(win: u64, r: f32, g: f32, b: f32, a: f32) -> HostGfxShutdownResult {
    let _ = win;
    if !gfx_open { return unit_err("gfx not open"); }
    if !frame_live {
        if !gfx::frame() { return unit_err("gfx::frame failed"); }
        frame_live = true;
    }
    clear_r = r;
    clear_g = g;
    clear_b = b;
    clear_a = a;
    rect_verts.resize(0);
    unit_ok()
}

fn impl_roc_gfx_draw_rect(
    win: u64, x: f32, y: f32, w: f32, h: f32,
    r: f32, g: f32, b: f32, a: f32,
) -> HostGfxShutdownResult {
    let _ = win;
    if !gfx_open { return unit_err("gfx not open"); }
    if !frame_live {
        if !gfx::frame() { return unit_err("gfx::frame failed"); }
        frame_live = true;
    }
    push_rect(x, y, w, h, r, g, b, a);
    unit_ok()
}

fn impl_roc_gfx_present(win: u64) -> HostGfxShutdownResult {
    let _ = win;
    if !gfx_open { return unit_err("gfx not open"); }
    if !frame_live {
        if !gfx::frame() { return unit_err("gfx::frame failed"); }
        frame_live = true;
    }

    end_pass_if_needed();

    // Copies / resource create must complete before begin_screen.
    if !ensure_gpu() {
        frame_live = false;
        rect_verts.resize(0);
        return unit_err("gfx gpu setup failed");
    }

    let n = rect_verts.len;
    if n >= 6 {
        if !upload_rect_buffer() {
            frame_live = false;
            rect_verts.resize(0);
            return unit_err("rect buffer upload failed");
        }
    }

    if !gfx::begin_screen(float4 { clear_r, clear_g, clear_b, clear_a }) {
        frame_live = false;
        rect_verts.resize(0);
        return unit_err("begin_screen failed");
    }
    in_pass = true;

    if n >= 6 {
        gfx::viewport(0.0, 0.0, gfx_w, gfx_h);
        gfx::bind(rect_pipeline);
        gfx::bind_texture(gfx::FRAGMENT, 0, white_tex, white_sampler);
        gfx::bind_vertex_buffer(rect_buffer);
        gfx::uniforms(gfx::VERTEX, 0, float4 { gfx_w, gfx_h, 0.0, 0.0 });
        gfx::draw(n);
    }

    gfx::end_pass();
    in_pass = false;
    frame_live = false;
    rect_verts.resize(0);
    unit_ok()
}

fn impl_roc_gfx_window_size(win: u64) -> HostGfxWindowSizeResult {
    let _ = win;
    if !gfx_open { return window_size_err("gfx not open"); }
    window_size_ok(gfx_w, gfx_h)
}

fn impl_roc_gfx_set_title(win: u64, title: RocStr) -> HostGfxShutdownResult {
    let _ = win;
    let _ = title;
    if !gfx_open { return unit_err("gfx not open"); }
    unit_ok()
}

fn impl_roc_gfx_key_down(win: u64, name: RocStr) -> HostGfxFrameResult {
    let _ = win;
    if !gfx_open { return frame_bool_err("gfx not open"); }
    let k = rocstr_to_bytes(name);
    frame_bool_ok(gfx::key_down(k))
}

fn impl_roc_gfx_key_pressed(win: u64, name: RocStr) -> HostGfxFrameResult {
    let _ = win;
    if !gfx_open { return frame_bool_err("gfx not open"); }
    let k = rocstr_to_bytes(name);
    frame_bool_ok(gfx::key_pressed(k))
}

fn impl_roc_gfx_mouse_delta(win: u64) -> HostGfxMouseDeltaResult {
    let _ = win;
    if !gfx_open { return mouse_delta_err("gfx not open"); }
    let d = gfx::mouse_delta();
    mouse_delta_ok(d.x as f32, d.y as f32)
}

fn impl_roc_gfx_mouse_pos(win: u64) -> HostGfxMousePosResult {
    let _ = win;
    if !gfx_open { return mouse_pos_err("gfx not open"); }
    mouse_pos_ok(0.0, 0.0)
}

fn impl_roc_gfx_mouse_down(win: u64, button: i32) -> HostGfxFrameResult {
    let _ = win;
    let _ = button;
    if !gfx_open { return frame_bool_err("gfx not open"); }
    frame_bool_ok(false)
}

fn impl_roc_gfx_set_mouse_relative(win: u64, on: bool) -> HostGfxShutdownResult {
    let _ = win;
    if !gfx_open { return unit_err("gfx not open"); }
    // ignore failure; keyboard still works
    let _ = gfx::set_mouse_relative(on);
    unit_ok()
}

fn impl_roc_gfx_set_cursor_visible(win: u64, on: bool) -> HostGfxShutdownResult {
    let _ = win;
    let _ = on;
    if !gfx_open { return unit_err("gfx not open"); }
    unit_ok()
}

fn impl_roc_gfx_delta_time(win: u64) -> HostGfxDeltaTimeResult {
    let _ = win;
    if !gfx_open { return delta_time_err("gfx not open"); }
    delta_time_ok(gfx::delta_time() as f64)
}

// Texture / textured-quad: keep surface API; implement with real gfx::texture*
// when you want atlas uploads from Roc (still app-owned pixel data).
fn impl_roc_gfx_texture_create(w: i32, h: i32) -> HostGfxInitResult {
    let _ = w;
    let _ = h;
    if !gfx_open { return init_err("gfx not open"); }
    init_err("texture_create not implemented")
}

fn impl_roc_gfx_texture_destroy(tex: u64) -> HostGfxShutdownResult {
    let _ = tex;
    unit_ok()
}

fn impl_roc_gfx_texture_upload_rgba(tex: u64, rgba: RocList) -> HostGfxShutdownResult {
    let _ = tex;
    let _ = rgba;
    unit_err("texture_upload not implemented")
}

fn impl_roc_gfx_draw_textured_quad(
    win: u64, x: f32, y: f32, qw: f32, qh: f32,
    tex: u64, u0: f32, v0: f32, u1: f32, v1: f32,
) -> HostGfxShutdownResult {
    let _ = win; let _ = x; let _ = y; let _ = qw; let _ = qh;
    let _ = tex; let _ = u0; let _ = v0; let _ = u1; let _ = v1;
    unit_ok()
}
