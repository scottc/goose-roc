// Thin Roc ↔ Goose gfx bridge. Generic GPU + window only.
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

struct RectVert {
    pos: float2,
    uv: float2,
    rectangle: float4,
    color: float4,
}
var rect_verts: RectVert[>..] = [];
let RECT_MAX: i64 = 65536;

var pipe_color2d: gfx::Pipeline = gfx::Pipeline { id: 0 };
var pipe_tex2d: gfx::Pipeline = gfx::Pipeline { id: 0 };
var pipe_tex3d: gfx::Pipeline = gfx::Pipeline { id: 0 };
var rect_buffer: gfx::Buffer = gfx::Buffer { id: 0 };
var white_tex: gfx::Texture = gfx::Texture { id: 0 };
var default_sampler: gfx::Sampler = gfx::Sampler { id: 0 };
var gpu_ready = false;

let TEX_MAX: i64 = 64;
let BUF_MAX: i64 = 64;
var tex_tab: gfx::Texture[TEX_MAX];
var tex_used: bool[TEX_MAX];
var buf_tab: gfx::Buffer[BUF_MAX];
var buf_used: bool[BUF_MAX];
var tables_init = false;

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
            + clamp(floor(uv * rectangle.zw), vec2(0.0), rectangle.zw - 1.0) + 0.5;
        result = texture(atlas, texel / vec2(1.0, 1.0)) * color;
    }
""";

let tex2d_vs = """
    layout(location = 0) in vec2 a_pos;
    layout(location = 1) in vec2 a_uv;
    layout(location = 2) in vec4 a_color;
    layout(set = 1, binding = 0) uniform Canvas { vec4 screen; };
    layout(location = 0) out vec2 uv;
    layout(location = 1) out vec4 color;
    void main() {
        uv = a_uv;
        color = a_color;
        gl_Position = vec4(
            a_pos.x / screen.x * 2.0 - 1.0,
            1.0 - a_pos.y / screen.y * 2.0,
            0.0, 1.0);
    }
""";
let tex2d_fs = """
    layout(location = 0) in vec2 uv;
    layout(location = 1) in vec4 color;
    layout(set = 2, binding = 0) uniform sampler2D atlas;
    layout(location = 0) out vec4 result;
    void main() {
        result = texture(atlas, uv) * color;
    }
""";

let tex3d_vs = """
    layout(location = 0) in vec3 a_pos;
    layout(location = 1) in vec2 a_uv;
    layout(location = 2) in vec4 a_rectangle;
    layout(location = 3) in float a_light;
    layout(set = 1, binding = 0) uniform Camera { mat4 view_proj; vec4 eye; };
    layout(location = 0) out vec2 uv;
    layout(location = 1) flat out vec4 rectangle;
    layout(location = 2) flat out float light;
    layout(location = 3) out vec3 direction;
    void main() {
        uv = a_uv;
        rectangle = a_rectangle;
        light = a_light;
        direction = a_pos - eye.xyz;
        gl_Position = view_proj * vec4(a_pos, 1.0);
    }
""";
let tex3d_fs = """
    layout(location = 0) in vec2 uv;
    layout(location = 1) flat in vec4 rectangle;
    layout(location = 2) flat in float light;
    layout(location = 3) in vec3 direction;
    layout(set = 2, binding = 0) uniform sampler2D atlas;
    layout(location = 0) out vec4 result;
    void main() {
        vec2 local = fract(uv);
        float shade = max(light, 0.0);
        shade *= max(0.38, 1.0 - length(direction) / 1800.0);
        vec2 den = max(rectangle.zw, vec2(1.0));
        vec4 sample_color = texture(atlas, (rectangle.xy + local * den) / den);
        if (rectangle.z > 1.5) {
            vec2 texel = rectangle.xy + floor(local * den) + 0.5;
            sample_color = texture(atlas, texel / vec2(2048.0, 4096.0));
        }
        if (sample_color.a < 0.5) discard;
        result = vec4(sample_color.rgb * shade, 1.0);
    }
""";

fn tables_ensure() {
    if tables_init { return; }
    for i in TEX_MAX {
        tex_used[i] = false;
        tex_tab[i] = gfx::Texture { id: 0 };
    }
    for i in BUF_MAX {
        buf_used[i] = false;
        buf_tab[i] = gfx::Buffer { id: 0 };
    }
    tables_init = true;
}

fn end_pass_if_needed() {
    if in_pass {
        gfx::end_pass();
        in_pass = false;
    }
}

fn ensure_gpu() -> bool {
    if gpu_ready { return true; }
    tables_ensure();

    pipe_color2d = gfx::pipeline(
        embed_shader("vert", rect_vs),
        embed_shader("frag", rect_fs),
        gfx::PipelineDesc { blend: gfx::BLEND_ALPHA },
    );
    if pipe_color2d.id == 0 { return false; }

    pipe_tex2d = gfx::pipeline(
        embed_shader("vert", tex2d_vs),
        embed_shader("frag", tex2d_fs),
        gfx::PipelineDesc { blend: gfx::BLEND_ALPHA },
    );
    if pipe_tex2d.id == 0 { return false; }

    pipe_tex3d = gfx::pipeline(
        embed_shader("vert", tex3d_vs),
        embed_shader("frag", tex3d_fs),
        gfx::PipelineDesc { depth_test: true, depth_write: true },
    );
    if pipe_tex3d.id == 0 { return false; }

    white_tex = gfx::texture2d(1, 1);
    if white_tex.id == 0 { return false; }
    var white_px: u8[4] = [255, 255, 255, 255];
    if !gfx::update_texture(white_tex, white_px) { return false; }

    default_sampler = gfx::sampler(gfx::NEAREST, gfx::CLAMP);
    if default_sampler.id == 0 { return false; }

    gpu_ready = true;
    return true;
}

fn push_rect(x: f32, y: f32, w: f32, h: f32, r: f32, g: f32, b: f32, a: f32) {
    if rect_verts.len + 6 > RECT_MAX { return; }
    let x0 = x;
    let y0 = y;
    let x1 = x + w;
    let y1 = y + h;
    let col = float4 { r, g, b, a };
    let rect = float4 { 0.0, 0.0, 1.0, 1.0 };
    rect_verts.push(RectVert { float2 { x0, y0 }, float2 { 0.0, 0.0 }, rect, col });
    rect_verts.push(RectVert { float2 { x1, y0 }, float2 { 1.0, 0.0 }, rect, col });
    rect_verts.push(RectVert { float2 { x0, y1 }, float2 { 0.0, 1.0 }, rect, col });
    rect_verts.push(RectVert { float2 { x1, y0 }, float2 { 1.0, 0.0 }, rect, col });
    rect_verts.push(RectVert { float2 { x1, y1 }, float2 { 1.0, 1.0 }, rect, col });
    rect_verts.push(RectVert { float2 { x0, y1 }, float2 { 0.0, 1.0 }, rect, col });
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
    return true;
}

fn alloc_tex() -> i64 {
    tables_ensure();
    for i in TEX_MAX {
        if !tex_used[i] {
            tex_used[i] = true;
            return i;
        }
    }
    return -1;
}

fn alloc_buf() -> i64 {
    tables_ensure();
    for i in BUF_MAX {
        if !buf_used[i] {
            buf_used[i] = true;
            return i;
        }
    }
    return -1;
}

// list.bytes is already a host pointer (u64); copy into a Goose growable.
fn roc_list_to_bytes(list: RocList) -> u8[>..] {
    var tmp: u8[>..] = [];
    if list.length > 0 && list.bytes != 0 {
        tmp.resize(list.length as i64, 0);
        memmove_u64(addr_of(tmp[0]), list.bytes, list.length as i64);
    }
    return tmp;
}

fn unit_ok() -> HostGfxShutdownResult {
    return HostGfxShutdownResult {
        p0: 0, p1: 0, p2: 0, tag: 1,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    };
}
fn unit_err(msg: const u8[:]) -> HostGfxShutdownResult {
    let s = bytes_to_rocstr(msg);
    return HostGfxShutdownResult {
        p0: s.bytes, p1: s.cap, p2: s.len, tag: 0,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    };
}
fn init_ok(handle: u64) -> HostGfxInitResult {
    return HostGfxInitResult {
        p0: handle, p1: 0, p2: 0, tag: 1,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    };
}
fn init_err(msg: const u8[:]) -> HostGfxInitResult {
    let s = bytes_to_rocstr(msg);
    return HostGfxInitResult {
        p0: s.bytes, p1: s.cap, p2: s.len, tag: 0,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    };
}
fn frame_bool_ok(v: bool) -> HostGfxFrameResult {
    return HostGfxFrameResult {
        p0: if v { 1 } else { 0 }, p1: 0, p2: 0, tag: 1,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    };
}
fn frame_bool_err(msg: const u8[:]) -> HostGfxFrameResult {
    let s = bytes_to_rocstr(msg);
    return HostGfxFrameResult {
        p0: s.bytes, p1: s.cap, p2: s.len, tag: 0,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    };
}
fn poll_ok_none() -> HostGfxPollResult {
    return HostGfxPollResult {
        p0: 0, p1: 0, p2: 0, p3: 5, tag: 1,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    };
}
fn poll_err(msg: const u8[:]) -> HostGfxPollResult {
    let s = bytes_to_rocstr(msg);
    return HostGfxPollResult {
        p0: s.bytes, p1: s.cap, p2: s.len, p3: 0, tag: 0,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    };
}
fn window_size_ok(w: i32, h: i32) -> HostGfxWindowSizeResult {
    let bits = (h as u64) & 0xffffffff | (((w as u64) & 0xffffffff) << 32);
    return HostGfxWindowSizeResult {
        p0: bits, p1: 0, p2: 0, tag: 1,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    };
}
fn window_size_err(msg: const u8[:]) -> HostGfxWindowSizeResult {
    let s = bytes_to_rocstr(msg);
    return HostGfxWindowSizeResult {
        p0: s.bytes, p1: s.cap, p2: s.len, tag: 0,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    };
}
fn mouse_pos_ok(x: f32, y: f32) -> HostGfxMousePosResult {
    let xb = f32_bits(x);
    let yb = f32_bits(y);
    return HostGfxMousePosResult {
        p0: (xb & 0xffffffff) | (yb << 32), p1: 0, p2: 0, tag: 1,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    };
}
fn mouse_pos_err(msg: const u8[:]) -> HostGfxMousePosResult {
    let s = bytes_to_rocstr(msg);
    return HostGfxMousePosResult {
        p0: s.bytes, p1: s.cap, p2: s.len, tag: 0,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    };
}
fn mouse_delta_ok(dx: f32, dy: f32) -> HostGfxMouseDeltaResult {
    let xb = f32_bits(dx);
    let yb = f32_bits(dy);
    return HostGfxMouseDeltaResult {
        p0: (xb & 0xffffffff) | (yb << 32), p1: 0, p2: 0, tag: 1,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    };
}
fn mouse_delta_err(msg: const u8[:]) -> HostGfxMouseDeltaResult {
    let s = bytes_to_rocstr(msg);
    return HostGfxMouseDeltaResult {
        p0: s.bytes, p1: s.cap, p2: s.len, tag: 0,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    };
}
fn delta_time_ok(v: f64) -> HostGfxDeltaTimeResult {
    return HostGfxDeltaTimeResult {
        p0: f64_bits(v), p1: 0, p2: 0, tag: 1,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    };
}
fn delta_time_err(msg: const u8[:]) -> HostGfxDeltaTimeResult {
    let s = bytes_to_rocstr(msg);
    return HostGfxDeltaTimeResult {
        p0: s.bytes, p1: s.cap, p2: s.len, tag: 0,
        _pad0: 0, _pad1: 0, _pad2: 0, _pad3: 0, _pad4: 0, _pad5: 0, _pad6: 0,
    };
}

fn impl_roc_gfx_init(title: RocStr, w: i32, h: i32) -> HostGfxInitResult {
    if gfx_open { return init_err("gfx already open"); }
    let t = rocstr_to_bytes(title);
    if !gfx::open(t, w, h) { return init_err("gfx::open failed"); }
    gfx_open = true;
    gfx_w = w;
    gfx_h = h;
    in_pass = false;
    frame_live = false;
    rect_verts.resize(0);
    gpu_ready = false;
    if !ensure_gpu() {
        gfx::close();
        gfx_open = false;
        return init_err("gfx gpu setup failed");
    }
    return init_ok(1);
}

fn impl_roc_gfx_shutdown(win: u64) -> HostGfxShutdownResult {
    let _ = win;
    if !gfx_open { return unit_ok(); }
    end_pass_if_needed();
    tables_ensure();
    for i in TEX_MAX {
        if tex_used[i] && tex_tab[i].id != 0 {
            gfx::release(tex_tab[i]);
            tex_tab[i] = gfx::Texture { id: 0 };
            tex_used[i] = false;
        }
    }
    for i in BUF_MAX {
        if buf_used[i] && buf_tab[i].id != 0 {
            gfx::release(buf_tab[i]);
            buf_tab[i] = gfx::Buffer { id: 0 };
            buf_used[i] = false;
        }
    }
    if rect_buffer.id != 0 {
        gfx::release(rect_buffer);
        rect_buffer = gfx::Buffer { id: 0 };
    }
    if white_tex.id != 0 {
        gfx::release(white_tex);
        white_tex = gfx::Texture { id: 0 };
    }
    if default_sampler.id != 0 {
        gfx::release(default_sampler);
        default_sampler = gfx::Sampler { id: 0 };
    }
    if pipe_color2d.id != 0 {
        gfx::release(pipe_color2d);
        pipe_color2d = gfx::Pipeline { id: 0 };
    }
    if pipe_tex2d.id != 0 {
        gfx::release(pipe_tex2d);
        pipe_tex2d = gfx::Pipeline { id: 0 };
    }
    if pipe_tex3d.id != 0 {
        gfx::release(pipe_tex3d);
        pipe_tex3d = gfx::Pipeline { id: 0 };
    }
    gpu_ready = false;
    gfx::close();
    gfx_open = false;
    frame_live = false;
    rect_verts.resize(0);
    return unit_ok();
}

fn impl_roc_gfx_frame(win: u64) -> HostGfxFrameResult {
    let _ = win;
    if !gfx_open { return frame_bool_err("gfx not open"); }
    end_pass_if_needed();
    frame_live = false;
    if !gfx::frame() { return frame_bool_ok(false); }
    frame_live = true;
    return frame_bool_ok(true);
}

fn impl_roc_gfx_poll(win: u64) -> HostGfxPollResult {
    let _ = win;
    if !gfx_open { return poll_err("gfx not open"); }
    return poll_ok_none();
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
    return unit_ok();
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
    return unit_ok();
}

fn impl_roc_gfx_present(win: u64) -> HostGfxShutdownResult {
    let _ = win;
    if !gfx_open { return unit_err("gfx not open"); }
    if !frame_live {
        if !gfx::frame() { return unit_err("gfx::frame failed"); }
        frame_live = true;
    }
    end_pass_if_needed();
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
        gfx::bind(pipe_color2d);
        gfx::bind_texture(gfx::FRAGMENT, 0, white_tex, default_sampler);
        gfx::bind_vertex_buffer(rect_buffer);
        gfx::uniforms(gfx::VERTEX, 0, float4 { gfx_w, gfx_h, 0.0, 0.0 });
        gfx::draw(n);
    }
    gfx::end_pass();
    in_pass = false;
    frame_live = false;
    rect_verts.resize(0);
    return unit_ok();
}

fn impl_roc_gfx_window_size(win: u64) -> HostGfxWindowSizeResult {
    let _ = win;
    if !gfx_open { return window_size_err("gfx not open"); }
    return window_size_ok(gfx_w, gfx_h);
}

fn impl_roc_gfx_set_title(win: u64, title: RocStr) -> HostGfxShutdownResult {
    let _ = win;
    let _ = title;
    if !gfx_open { return unit_err("gfx not open"); }
    return unit_ok();
}

fn impl_roc_gfx_key_down(win: u64, name: RocStr) -> HostGfxFrameResult {
    let _ = win;
    if !gfx_open { return frame_bool_err("gfx not open"); }
    return frame_bool_ok(gfx::key_down(rocstr_to_bytes(name)));
}
fn impl_roc_gfx_key_pressed(win: u64, name: RocStr) -> HostGfxFrameResult {
    let _ = win;
    if !gfx_open { return frame_bool_err("gfx not open"); }
    return frame_bool_ok(gfx::key_pressed(rocstr_to_bytes(name)));
}
fn impl_roc_gfx_mouse_delta(win: u64) -> HostGfxMouseDeltaResult {
    let _ = win;
    if !gfx_open { return mouse_delta_err("gfx not open"); }
    let d = gfx::mouse_delta();
    return mouse_delta_ok(d.x, d.y);
}
fn impl_roc_gfx_mouse_pos(win: u64) -> HostGfxMousePosResult {
    let _ = win;
    if !gfx_open { return mouse_pos_err("gfx not open"); }
    return mouse_pos_ok(0.0, 0.0);
}
fn impl_roc_gfx_mouse_down(win: u64, button: i32) -> HostGfxFrameResult {
    let _ = win;
    let _ = button;
    if !gfx_open { return frame_bool_err("gfx not open"); }
    return frame_bool_ok(false);
}
fn impl_roc_gfx_set_mouse_relative(win: u64, on: bool) -> HostGfxShutdownResult {
    let _ = win;
    if !gfx_open { return unit_err("gfx not open"); }
    let _ = gfx::set_mouse_relative(on);
    return unit_ok();
}
fn impl_roc_gfx_set_cursor_visible(win: u64, on: bool) -> HostGfxShutdownResult {
    let _ = win;
    let _ = on;
    if !gfx_open { return unit_err("gfx not open"); }
    return unit_ok();
}
fn impl_roc_gfx_delta_time(win: u64) -> HostGfxDeltaTimeResult {
    let _ = win;
    if !gfx_open { return delta_time_err("gfx not open"); }
    return delta_time_ok(gfx::delta_time());
}

fn impl_roc_gfx_texture_create(w: i32, h: i32) -> HostGfxInitResult {
    if !gfx_open { return init_err("gfx not open"); }
    if !ensure_gpu() { return init_err("gpu setup failed"); }
    if w < 1 || h < 1 { return init_err("bad texture size"); }
    let slot = alloc_tex();
    if slot < 0 { return init_err("too many textures"); }
    let t = gfx::texture2d(w, h);
    if t.id == 0 {
        tex_used[slot] = false;
        return init_err("texture2d failed");
    }
    tex_tab[slot] = t;
    return init_ok((slot as u64) + 1);
}

fn impl_roc_gfx_texture_destroy(tex: u64) -> HostGfxShutdownResult {
    if tex == 0 { return unit_ok(); }
    let slot = (tex as i64) - 1;
    tables_ensure();
    if slot < 0 || slot >= TEX_MAX || !tex_used[slot] { return unit_ok(); }
    if tex_tab[slot].id != 0 { gfx::release(tex_tab[slot]); }
    tex_tab[slot] = gfx::Texture { id: 0 };
    tex_used[slot] = false;
    return unit_ok();
}

fn impl_roc_gfx_texture_upload_rgba(tex: u64, rgba: RocList) -> HostGfxShutdownResult {
    if !gfx_open { return unit_err("gfx not open"); }
    if in_pass { return unit_err("upload inside pass"); }
    if tex == 0 { return unit_err("bad texture"); }
    let slot = (tex as i64) - 1;
    tables_ensure();
    if slot < 0 || slot >= TEX_MAX || !tex_used[slot] { return unit_err("bad texture"); }
    let tmp = roc_list_to_bytes(rgba);
    if tmp.len == 0 { return unit_err("empty rgba"); }
    if !gfx::update_texture(tex_tab[slot], tmp) { return unit_err("update_texture failed"); }
    return unit_ok();
}

fn impl_roc_gfx_draw_textured_quad(
    win: u64, x: f32, y: f32, qw: f32, qh: f32,
    tex: u64, u0: f32, v0: f32, u1: f32, v1: f32,
) -> HostGfxShutdownResult {
    let _ = win;
    let _ = x;
    let _ = y;
    let _ = qw;
    let _ = qh;
    let _ = tex;
    let _ = u0;
    let _ = v0;
    let _ = u1;
    let _ = v1;
    return unit_ok();
}

fn impl_roc_gfx_sampler_nearest_clamp() -> HostGfxInitResult {
    if !gfx_open { return init_err("gfx not open"); }
    if !ensure_gpu() { return init_err("gpu setup failed"); }
    return init_ok(1);
}

fn impl_roc_gfx_buffer_create(cap: u64) -> HostGfxInitResult {
    if !gfx_open { return init_err("gfx not open"); }
    if !ensure_gpu() { return init_err("gpu setup failed"); }
    let slot = alloc_buf();
    if slot < 0 { return init_err("too many buffers"); }
    var nbytes = cap as i64;
    if nbytes < 256 { nbytes = 256; }
    var empty: u8[>..] = [];
    empty.resize(0, 0);
    let b = gfx::buffer(gfx::BUFFER_VERTEX, nbytes, empty);
    if b.id == 0 {
        buf_used[slot] = false;
        return init_err("buffer create failed");
    }
    buf_tab[slot] = b;
    return init_ok((slot as u64) + 1);
}

fn impl_roc_gfx_buffer_destroy(buf: u64) -> HostGfxShutdownResult {
    if buf == 0 { return unit_ok(); }
    let slot = (buf as i64) - 1;
    tables_ensure();
    if slot < 0 || slot >= BUF_MAX || !buf_used[slot] { return unit_ok(); }
    if buf_tab[slot].id != 0 { gfx::release(buf_tab[slot]); }
    buf_tab[slot] = gfx::Buffer { id: 0 };
    buf_used[slot] = false;
    return unit_ok();
}

fn impl_roc_gfx_buffer_update(buf: u64, data: RocList) -> HostGfxShutdownResult {
    if !gfx_open { return unit_err("gfx not open"); }
    if in_pass { return unit_err("buffer update inside pass"); }
    if buf == 0 { return unit_err("bad buffer"); }
    let slot = (buf as i64) - 1;
    tables_ensure();
    if slot < 0 || slot >= BUF_MAX || !buf_used[slot] { return unit_err("bad buffer"); }
    let tmp = roc_list_to_bytes(data);
    let nbytes = tmp.len;
    if nbytes == 0 { return unit_ok(); }
    if buf_tab[slot].id == 0 || gfx::buffer_size(buf_tab[slot]) < nbytes {
        if buf_tab[slot].id != 0 { gfx::release(buf_tab[slot]); }
        var cap = nbytes * 2;
        if cap < 4096 { cap = 4096; }
        buf_tab[slot] = gfx::buffer(gfx::BUFFER_VERTEX, cap, tmp);
        if buf_tab[slot].id == 0 { return unit_err("buffer realloc failed"); }
    } else {
        if !gfx::update_buffer(buf_tab[slot], tmp) { return unit_err("buffer update failed"); }
    }
    return unit_ok();
}

fn impl_roc_gfx_pipeline_builtin(id: u64) -> HostGfxInitResult {
    if !gfx_open { return init_err("gfx not open"); }
    if !ensure_gpu() { return init_err("gpu setup failed"); }
    if id >= 1 && id <= 3 {
        return init_ok(id);
    }
    return init_err("unknown builtin pipeline");
}

fn impl_roc_gfx_begin_pass(win: u64, r: f32, g: f32, b: f32, a: f32) -> HostGfxShutdownResult {
    let _ = win;
    if !gfx_open { return unit_err("gfx not open"); }
    if !frame_live {
        if !gfx::frame() { return unit_err("gfx::frame failed"); }
        frame_live = true;
    }
    end_pass_if_needed();
    clear_r = r;
    clear_g = g;
    clear_b = b;
    clear_a = a;
    if !gfx::begin_screen(float4 { r, g, b, a }) {
        return unit_err("begin_screen failed");
    }
    in_pass = true;
    return unit_ok();
}

fn impl_roc_gfx_end_pass(win: u64) -> HostGfxShutdownResult {
    let _ = win;
    if !gfx_open { return unit_err("gfx not open"); }
    if in_pass {
        gfx::end_pass();
        in_pass = false;
    }
    return unit_ok();
}

fn impl_roc_gfx_viewport(win: u64, x: f32, y: f32, w: f32, h: f32) -> HostGfxShutdownResult {
    let _ = win;
    if !gfx_open { return unit_err("gfx not open"); }
    if !in_pass { return unit_err("viewport outside pass"); }
    gfx::viewport(x, y, w, h);
    return unit_ok();
}

fn resolve_pipeline(id: u64) -> gfx::Pipeline {
    if id == 1 { return pipe_color2d; }
    if id == 2 { return pipe_tex2d; }
    if id == 3 { return pipe_tex3d; }
    return gfx::Pipeline { id: 0 };
}

fn impl_roc_gfx_bind_pipeline(win: u64, pipe: u64) -> HostGfxShutdownResult {
    let _ = win;
    if !gfx_open { return unit_err("gfx not open"); }
    if !in_pass { return unit_err("bind outside pass"); }
    if !ensure_gpu() { return unit_err("gpu setup failed"); }
    let p = resolve_pipeline(pipe);
    if p.id == 0 { return unit_err("bad pipeline"); }
    gfx::bind(p);
    return unit_ok();
}

fn impl_roc_gfx_bind_texture(win: u64, slot: u64, tex: u64, samp: u64) -> HostGfxShutdownResult {
    let _ = win;
    let _ = samp;
    if !gfx_open { return unit_err("gfx not open"); }
    if !in_pass { return unit_err("bind outside pass"); }
    if tex == 0 { return unit_err("bad texture"); }
    let tslot = (tex as i64) - 1;
    tables_ensure();
    if tslot < 0 || tslot >= TEX_MAX || !tex_used[tslot] { return unit_err("bad texture"); }
    gfx::bind_texture(gfx::FRAGMENT, slot as i32, tex_tab[tslot], default_sampler);
    return unit_ok();
}

fn impl_roc_gfx_bind_vertex_buffer(win: u64, buf: u64) -> HostGfxShutdownResult {
    let _ = win;
    if !gfx_open { return unit_err("gfx not open"); }
    if !in_pass { return unit_err("bind outside pass"); }
    if buf == 0 { return unit_err("bad buffer"); }
    let slot = (buf as i64) - 1;
    tables_ensure();
    if slot < 0 || slot >= BUF_MAX || !buf_used[slot] { return unit_err("bad buffer"); }
    gfx::bind_vertex_buffer(buf_tab[slot]);
    return unit_ok();
}

struct CameraU {
    view_proj: gfx::mat4,
    eye: float4,
}

fn u32_le_at(buf: u8[>..]&, off: i64) -> u32 {
    let b0 = buf[off] as u32;
    let b1 = buf[off + 1] as u32;
    let b2 = buf[off + 2] as u32;
    let b3 = buf[off + 3] as u32;
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
}

fn f32_le_at(buf: u8[>..]&, off: i64) -> f32 {
    return f32_from_bits(u32_le_at(buf, off));
}

fn u32_le_fixed(buf: u8[80], off: i64) -> u32 {
    let b0 = buf[off] as u32;
    let b1 = buf[off + 1] as u32;
    let b2 = buf[off + 2] as u32;
    let b3 = buf[off + 3] as u32;
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
}

fn f32_le_fixed(buf: u8[80], off: i64) -> f32 {
    return f32_from_bits(u32_le_fixed(buf, off));
}

fn impl_roc_gfx_uniforms(win: u64, slot: u64, data: RocList) -> HostGfxShutdownResult {
    let _ = win;
    if !gfx_open { return unit_err("gfx not open"); }
    if !in_pass { return unit_err("uniforms outside pass"); }

    var tmp = roc_list_to_bytes(data);

    if tmp.len == 16 {
        let x = f32_le_at(tmp, 0);
        let y = f32_le_at(tmp, 4);
        let z = f32_le_at(tmp, 8);
        let w = f32_le_at(tmp, 12);
        gfx::uniforms(gfx::VERTEX, slot as i32, float4 { x, y, z, w });
        return unit_ok();
    }

    if tmp.len == 80 {
        var fixed: u8[80] = [
            0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
            0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
            0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
            0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
            0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
        ];
        var i: i64 = 0;
        while i < 80 {
            if i < tmp.len {
                fixed[i] = tmp[i];
            }
            i = i + 1;
        }

        let at = float3 {
            f32_le_fixed(fixed, 0),
            f32_le_fixed(fixed, 4),
            f32_le_fixed(fixed, 8),
        };
        let up = float3 {
            f32_le_fixed(fixed, 12),
            f32_le_fixed(fixed, 16),
            f32_le_fixed(fixed, 20),
        };
        let fovy = f32_le_fixed(fixed, 24);
        let aspect = f32_le_fixed(fixed, 28);
        let znear = f32_le_fixed(fixed, 32);
        let zfar = f32_le_fixed(fixed, 36);
        let eye = float3 {
            f32_le_fixed(fixed, 64),
            f32_le_fixed(fixed, 68),
            f32_le_fixed(fixed, 72),
        };

        // Matrix multiply only — all parameters from Roc bytes
        let view = gfx::look_at(eye, at, up);
        let proj = gfx::perspective(fovy, aspect, znear, zfar);
        let cam = CameraU {
            view_proj: gfx::mul(proj, view),
            eye: float4 { eye.x, eye.y, eye.z, 0.0 },
        };
        gfx::uniforms(gfx::VERTEX, slot as i32, cam);
        return unit_ok();
    }

    return unit_err("unsupported uniform size");
}

fn impl_roc_gfx_f32_bits(x: f32) -> HostGfxInitResult {
    // Reuse init_ok payload as bits (tag Ok, p0 = bits)
    return init_ok(f32_bits(x));
}

fn impl_roc_gfx_draw(win: u64, n: u64) -> HostGfxShutdownResult {
    let _ = win;
    if !gfx_open { return unit_err("gfx not open"); }
    if !in_pass { return unit_err("draw outside pass"); }
    if n == 0 { return unit_ok(); }
    gfx::draw(n as i64);
    return unit_ok();
}
