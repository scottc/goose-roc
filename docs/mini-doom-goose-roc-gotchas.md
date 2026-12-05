# Goose + Roc design constraints (mini-doom / similar apps)

## Core Goose rules that bite us

- No general heap. All dynamic data lives on a small number of data stacks.
- At most **one resizable** (List, growable array, …) may be live per stack.
- A recursive function **must not** keep a growable live across the recursive call.  
  Scratch must end before the call; data that outlives the call is passed as a pool or view.
- Freeing is scope-based (one store). Intermediate lists from pure `List.append` recursion are therefore extremely expensive / fatal.

## Idiomatic patterns we should prefer

1. **Views over materialised lists**
   - Store `{start, size}` (or a slice) into a master buffer.
   - Provide `get_xxx(i)` that parses one record on demand.
   - Used successfully for WAD directory and (partially) for linedefs.

2. **Single top-level owner for large buffers**
   - The WAD `List(U8)` should be the *only* large resizable, owned at the top of `main!`.
   - Never pass it into a recursive function that also grows another list.
   - Ideal: put it in a slice-pool / host mmap region that recursive code only borrows.

3. **Build large collections with push-style loops or pools, not pure recursive append**
   - Goose `for` + `.push` is the happy path.
   - When writing Roc that compiles to Goose, avoid deep `List.append` recursion for anything that can grow beyond a few dozen elements.

4. **Error / Result handling**
   - Keep `Try` / `match` shallow inside recursive functions; deep nesting of matches increases frame size and makes the “one resizable” analysis harder.

## Common pitfalls observed in this project

- Recursive `load_XXX_go` that does `List.append` → data-stack explosion (even at 16 GB).
- Holding the whole WAD `List(U8)` in a record that is closed over by recursive ray-cast / collision / loading code.
- Materialising intermediate `List(U8)` for every lump “just in case”.
- Mixing many small recursive builders that each keep their own accumulator while a large buffer is still live.

## Practical rules for this codebase

- Map geometry → pure views (`ld_start`, `vx_start`, …) + `get_line` / `vertex_at`.
- Things / actors → keep the list tiny or build it with a non-recursive / pooled approach.
- Renderer & collision → indexed loops over `map.ld_count`, never over a materialised `List(Line)`.
- Host platform should eventually offer either:
  - `Os.read_file_pool!` / mmap that returns a stable slice not on ordinary data stacks, or
  - an explicit slice-pool API for the WAD and similar assets (already in use for the WAD).

---

## Gfx pipeline: thin host, app-owned rendering

**Do not** add game-specific entry points (`draw_world!`, Doom camera helpers, WAD-aware draws). Prefer granular effects that mirror Goose `gfx` so any app can orchestrate passes.

### Target surface (illustrative)

```text
texture_create / destroy / upload_rgba
sampler_create (or one default nearest/clamp)
buffer_create / destroy / update
pipeline_create  — or a few builtin pipeline ids by layout
begin_pass / end_pass
viewport
bind_pipeline / bind_texture / bind_vertex_buffer
uniforms!(stage, slot, bytes)
draw!(vertex_count)
```

App (Roc) owns: atlas packing, mesh bytes, camera/uniform bytes, pass ordering. Host owns: GPU objects and the Goose `gfx` calls behind handles.

### Real constraints (not “must be Doom-specific”)

1. **Handles, not Goose values**  
   Roc cannot hold a `gfx::Pipeline` (or texture/buffer/sampler) value. The host maps `U64` ↔ GPU objects.

2. **Shaders**  
   Pipelines need shader source at create time. Options:
   - Host ships a few **fixed layouts** (e.g. textured mesh with a documented vertex stride, colored 2D rect). Roc selects a pipeline id — still generic.
   - Or `pipeline_create!(vs_str, fs_str, flags)` if runtime compile/load is acceptable (harder; depends on Goose).

3. **Uniforms are raw bytes**  
   Roc passes `List(U8)` (or a fixed float blob) matching the shader UBO layout. Mat4 / `look_at` can live in Roc or a tiny host helper; neither is game-specific.

4. **Pass state machine**  
   Texture and buffer **updates must stay outside** an active render pass. Documented order:

   ```text
   update resources → begin_pass → bind / uniforms / draw → end_pass
   ```

5. **Call overhead**  
   Hundreds of Roc→host effects per frame can cost more than one mega-helper. Prefer **batching**: one vertex buffer upload, one `draw`, same as the Goose mini_doom sample.

6. **Glue / ABI**  
   Each effect needs Host declaration, glue, and `impl_roc_gfx_*`. Verbose, not a fundamental blocker.

### What we deliberately avoid

- Host knowledge of WAD, linedefs, atlas shelf packing, or weapon logic.
- A single `draw_world!`-style API that freezes camera + mesh + texture policy into the platform.
- Software ray column rendering as the long-term path (fine as a bootstrap; GPU mesh + textures is the goal).

### Relation to data-stack rules

- Mesh and atlas pixels are large: build/upload via **pools or a single owner buffer**, not recursive `List.append` of vertices while the WAD slice is live on the same stack story.
- Prefer: fill a host buffer with `buffer_update` from a pooled/flat byte region, or build vertex bytes in a dedicated pool, then draw by handle + count.
