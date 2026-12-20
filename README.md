# deeznuts.nvim

A spinning 3D ASCII torus (donut) plugin for Neovim with custom hex gradients, colorscheme-linked palettes, and a non-intrusive background overlay mode so you can keep coding while it spins.

## Features

- **3D ASCII Torus Renderer**: Real-time perspective-projected torus with z-buffering and configurable luminance characters (`.,-~:;=!*#$@`).
- **Two Window Modes**:
  - `float` (default): Interactive centered floating window (`zindex = 50`) with buffer-local playback keymaps, so bare `:Deeznuts` / `:Deeznuts start` lands you in a focused, closable float. Float-only options live under `float_mode` (`focusable`, `border`, `title`, `paused_title`); background windows are always non-focusable and borderless.
  - `background`: Non-focusable floating overlay (`zindex = 5`) with configurable `background_mode.winblend` transparency, `background_mode.corner` placement, and **syntax adaptation via transparent passthrough** (`background_mode.adapt_syntax`, toggleable live)—donut cells overlapping underlying code are blank, so the real buffer text with its exact native colors (plus an intact cursor block) shows straight through the float. No character copying or color resolution is involved. Window chrome also wins over donut glyphs: line-number/sign/fold gutters, winbar, statusline, split separators, tabline, and the command-line row are blanked in the donut buffer so their native highlights always show through (background-only painting inside the text area, e.g. `CursorLine`, is not protected).
  - In both modes the donut buffer's filetype is `deeznuts_window`, so you can target it from your own autocmds and keymaps.
- **Dynamic Color Modes**:
  - **Colorscheme Highlights**: Resolves foreground colors from your active colorscheme's highlight groups (e.g., `Function`, `Keyword`, `Type`) and automatically refreshes on `ColorScheme` changes.
  - **Custom Hex Gradients**: Smooth closed-loop interpolation across any list of 3- or 6-digit hex colors.
- **Live Controls**: Pause, resume, single-frame step, resize, and cycle color palettes on the fly—even while typing in command-line (`:`) mode.
- **Smoothness Engine**: Precomputed torus sample geometry (no per-frame sin/cos), backface culling before projection, reusable render buffers (no per-frame allocation/GC hitches), differential row rendering (unchanged rows are never rewritten), and a **deadline scheduler with time-based motion**—frames are aimed at absolute deadlines, deadlines missed during a stall (typing burst, pending keymap prefix, underlay rebuild) are dropped instead of burst-rendered, and rotation/hue advance by real elapsed time (clamped) so the spin neither slows down nor teleports. If frames persistently eat most of the frame budget, sampling density temporarily steps down (dynamic resolution) and restores itself when there is headroom; full quality is always the default steady state.
- **Constant Footprint Over Long Runs**: Built to spin for hours without degrading—sample trig tables are computed once, render scratch buffers are reused at a fixed maximum size, the underlay/previous-frame caches hold exactly one frame and are replaced (never appended to), extmarks are cleared per dirty row instead of accumulating, and the scratch buffer runs with undo disabled. Heap and per-frame cost plateau after warmup (verified over thousands of frames: GC heap flat, extmark count stable, ms/frame unchanged).

## Requirements

- Neovim `>= 0.9` (uses `vim.api.nvim_get_hl` and floating window titles)
- `vim.opt.termguicolors = true` for hex and colorscheme foreground palettes

## Installation

### [lazy.nvim](https://github.com/folke/lazy.nvim)

```lua
return {
 "radvil/deeznuts.nvim",
 config = function()
  require("deeznuts").setup()
 end,
}
```

## Quick Start

Toggle the donut immediately with the default configuration:

```vim
:Deeznuts
```

Or start the transparent background-overlay preset:

```vim
:Deeznuts background_mode
```

## Commands

The main `:Deeznuts` command takes subcommands (Tab-completion on the subcommand), and `:DeeznutsToggle` covers the quick toggles:

| Command | Description |
| --- | --- |
| `:Deeznuts` / `:Deeznuts [width] [height]` | Toggle the spinning donut (optionally overriding `width` and `height`; historical bare-command behavior). |
| `:Deeznuts start [width] [height]` | Start (or restart) the donut. |
| `:Deeznuts stop` | Stop the animation and close the donut window. |
| `:Deeznuts step [frames]` | While paused, advance the animation by a signed integer number of frames (default `1` forward; negative steps back, e.g. `step -2`). This never moves the window — use `:Deeznuts position` / `:DeeznutsCycle position` (or `:Deeznuts move` in background mode) for that. |
| `:Deeznuts background_mode` | Background coding preset (`80x80`, centered, `winblend = 100`, syntax adaptation on, `Function`/`Keyword`/`Type` highlights). |
| `:Deeznuts resize <float>` | Scale the current size by a positive factor (e.g. `resize 1.5` grows 50%, `resize 0.5` halves), clamped to the configured resize bounds — a resize that hits a min/max bound warns naming the bound(s). Size and bound notifications are debounced 250ms (a burst of resize steps delivers one latest message; validation errors stay immediate). The resulting current size is adopted by later shows. |
| `:Deeznuts attach [filetype]` | Attach to buffers of a filetype (e.g. `dashboard`): spin while one is displayed, detach permanently when it closes. Attachment always forces background mode (non-focusable overlay; `mode` is not an attach option and is ignored if passed; your configured mode resumes after detach). With no argument, auto-attaches to the current buffer's filetype unless excluded via `background_mode.exclude_filetypes`. See `attach()` below. |
| `:Deeznuts position <corner>` | Move the donut to a named position (`center`, `top_right`, `bottom_right`, `bottom_left`, `top_left`); completion offered. Clears any free position set by `move`. Position notifications are debounced 250ms like resize ones (independent channels; errors immediate). |
| `:Deeznuts move <up\|down\|left\|right> [cells]` | **Background mode only** (rejected with a notification in `float` mode): shift the overlay by whole screen cells (default `1`); directions are completed. The first move pins a free position that overrides `background_mode.corner` (persisted across hide/show); `position` commands snap back. With `background_mode.wrap = false` moves clamp at the screen edge and warn (edge warnings debounced 250ms on their own channel, so spamming into an edge warns once); with `true` the overflow wraps around. The plugin installs no move keymaps — bind your own, e.g. Alt+Arrow for 1-cell steps (`vim.keymap.set("n", "<A-Up>", "<cmd>Deeznuts move up<CR>")`), Shift+Arrow for chunkier ones (`<S-Up>` → `:Deeznuts move up 4`; terminal-dependent — some terminals collapse Shift+Arrow to plain Arrow). |
| `:Deeznuts detach` | Remove any attachment (and stop the donut if it was auto-started). |
| `:Deeznuts help` | Show the command list in a floating window (`q` / `<Esc>` / `<CR>` closes it and returns focus). |
| `:DeeznutsToggle` / `:DeeznutsToggle show` | Show/hide toggle (no argument defaults to `show`). Showing adopts the current size, colors, position, blend, and fade state. |
| `:DeeznutsToggle pause` | Toggle pause state. |
| `:DeeznutsToggle colorscheme` | Toggle between the colorscheme highlight (`hl_groups`) and custom hex (`hex`) modes within the current palette spec on the fly. No-op (with a warning) if the other mode's list is unset in the current spec. |
| `:DeeznutsToggle blend` | Toggle syntax adaptation (transparent passthrough) on or off in `background` mode on the fly. |
| `:DeeznutsToggle fade_level` | Toggle the visible-glyph fade toward the background color on the fly. |
| `:DeeznutsCycle` / `:DeeznutsCycle position` / `:DeeznutsCycle position clockwise` | Move the donut to the next corner position, cycling clockwise (`top_right → bottom_right → bottom_left → top_left → center`). The direction is optional and defaults to clockwise (bare `:DeeznutsCycle` included). |
| `:DeeznutsCycle position counter_clockwise` | Move the donut to the previous corner position (reverse cycle). |
| `:DeeznutsCycle fade_level [1|-1]` | Step the glyph fade by +0.1 / −0.1 (clamped 0–1; stepping past 0% or 100% warns). No direction defaults to `1`. |
| `:DeeznutsCycle palette [1|-1]` | Move to the next (`1`) or previous (`-1`) palette spec in `colors.palette_presets` (first entry is the initial/default palette; a built-in default spec is used when none are configured). Applying a spec resets its active mode by precedence (`hl_groups` first); flip within it with `:DeeznutsToggle colorscheme`. No direction defaults to `1`. |
| `:DeeznutsCycle size [smaller|bigger|default]` | Step the current size down/up by the configured resize steps, or reset it to the preference size (the last explicit setup/start `width`/`height`). No direction defaults to `default`. |

## Keymaps (Interactive / Focusable Mode)

When `float_mode.focusable` is `true` (the default in `mode = "float"`), the following buffer-local Normal-mode mappings are active:

| Key | Action |
| --- | --- |
| `q` / `<Esc>` | Stop and close the donut |
| `<Space>` / `p` | Pause or resume |
| `.` | Step forward one frame (while paused) |
| `c` | Cycle palette spec |
| `s` | Toggle syntax adaptation (background mode) |

## Configuration

Call `require("deeznuts").setup(opts)` to override any defaults:

```lua
require("deeznuts").setup({
 fps = 24,
 speed_a = 0.07,
 speed_b = 0.03,
 k2 = 6,
 margin_x = 2,
 margin_y = 1,
 margin = nil,
 chars = ".,-~:;=!*#$@",
 dynamic_sampling = true, -- dynamic sample-density scaling under load

 -- colors & palettes: palettes are presets; first entry is active on setup
 colors = {
  palette_presets = nil, -- e.g. { { hl_groups = {...}, hex = {...} }, { ... } }, or a function returning that list; nil = built-in default spec
  palette_speed = 4.0,
  palette_spread = 3.5,
  palette_steps = 60,
  fade_level = {
   initial = 0.0, -- initial visible-glyph fade toward bg (0..1, 0 = opaque)
   toggled = 0.5, -- fade level used when toggling fade on from opaque
  },
 },
 -- window & positioning
 mode = "float", -- "float" (default) | "background"
 zindex = nil, -- window stacking order (nil = 5 background / 50 float; attach auto-raises over floating hosts)
 window_hl_group = "NormalFloat",

 -- width/height = preference size; resizes track a separate current size
 size = {
  width = 48,
  height = 20,
  scale = 0.85,
  step_width = 4, -- per-step delta for `:DeeznutsCycle size smaller|bigger`
  step_height = 2,
  min_width = 24, -- seen-able floor for resizes
  min_height = 12,
  max_width = nil, -- nil = screen max (columns - 4)
  max_height = nil, -- nil = screen max (lines - 4)
 },

 -- achieves 55-70% CPU reduction with imperceptible visual changes
 performance = {
  quality = "low", -- initial density: "high" (28k, full) | "low" (17.5k, default) | "ultra-low" (12k)
  use_reciprocal_lut = true, -- fast 1/z via LUT (5-10x faster than division; +5KB memory)
  early_culling = true, -- skip off-screen samples (30-40% reduction; zero memory cost)
 },

 -- float mode only
 float_mode = {
  focusable = true, -- window takes focus on open (playback keymaps installed only then)
  border = "none",
  title = "",
  paused_title = " [PAUSED] ",
 },

  -- background_mode is always non-focusable and borderless
  background_mode = {
    adapt_syntax = true, -- transparent passthrough (false = donut over everything)
    winblend = 100, -- 0-100 (100 = fully see-through float)
    corner = "center", -- "center" | "bottom_right" | "top_right" | "bottom_left" | "top_left"
    offset_x = 2,
    offset_y = 1,
    notify = true, -- false silences notifications.
    notification_duration = 10000, -- ms on screen (vim.notify timeout; nil = Neovim default)
    wrap = false, -- false: move clamps at screen edge. Warns (if notify = true)
    scale = nil, -- bg-only torus scale (nil = inherit top-level scale)
    margin_x = nil, -- nil = inherit top-level
    margin_y = nil, --nil = inherit top-level
    margin = nil, --nil = inherit top-level 
    exclude_filetypes = {}, -- `:Deeznuts attach` will ignore these
  },
})
```

### Option Reference

#### Size & Resizing

| Option | Type | Default | Description |
| --- | --- | --- | --- |
| `size.width` | `integer` | `48` | Window width in columns (clamped to `vim.o.columns - 4`). `width`/`height` together are the preference size: resizes adjust a separate current size, shows adopt the current size, and `:DeeznutsCycle size default` resets the current size to this preference. |
| `size.height` | `integer` | `20` | Window height in rows (clamped to `vim.o.lines - 4`). |
| `size.scale` | `number` | `0.85` | Torus fill scale within the drawable area (clamped to `0.1`–`1.0`). In `"background"` mode, `background_mode.scale` overrides this when set. |
| `size.step_width` | `integer` | `4` | Per-step width delta for `:DeeznutsCycle size smaller|bigger` (minimum 1). |
| `size.step_height` | `integer` | `2` | Per-step height delta for `:DeeznutsCycle size smaller|bigger` (minimum 1). |
| `size.min_width` | `integer` | `24` | Minimum window width for resizes (the seen-able floor). |
| `size.min_height` | `integer` | `12` | Minimum window height for resizes (the seen-able floor). |
| `size.max_width` | `integer\|nil` | `nil` | Maximum window width for resizes; `nil` = current screen max (`vim.o.columns - 4`). |
| `size.max_height` | `integer\|nil` | `nil` | Maximum window height for resizes; `nil` = current screen max (`vim.o.lines - 4`). |

#### Rendering & Animation

| Option | Type | Default | Description |
| --- | --- | --- | --- |
| `fps` | `integer` | `24` | Target frames per second. |
| `speed_a` | `number` | `0.07` | Rotation increment around the X-axis per frame. |
| `speed_b` | `number` | `0.03` | Rotation increment around the Z-axis per frame. |
| `k2` | `number` | `6` | Viewer distance constant for 3D projection. |
| `margin_x` | `integer` | `2` | Horizontal inner padding in columns. |
| `margin_y` | `integer` | `1` | Vertical inner padding in rows. |
| `margin` | `integer\|table\|nil` | `nil` | Shorthand padding overriding `margin_x`/`margin_y` (accepts a number or `{ x, y, left, right, top, bottom }`). |
| `chars` | `string` | `".,-~:;=!*#$@"` | Luminance character ramp ordered from darkest to brightest. |
| `dynamic_sampling` | `boolean` | `true` | Deadline-scheduled, wall-clock motion plus dynamic sample-density scaling: if frames keep exceeding ~85% of the frame budget, the torus is sampled more sparsely (up to 3×) until headroom returns. Set `false` to disable only the density scaling (full sampling at all times; the deadline schedule and time-based motion remain). |

#### Window & Positioning

| Option | Type | Default | Description |
| --- | --- | --- | --- |
| `mode` | `"float"\|"background"` | `"float"` | `"float"` (default) opens a centered interactive float; `"background"` opens a low-zindex non-focusable overlay (see the `background_mode` group). |
| `zindex` | `integer\|nil` | `nil` | Window stacking order. `nil` = mode default (`5` background / `50` float). `attach()` auto-raises it above a floating target window (e.g. neo-tree float) when left nil; an explicit value in attach/start opts is respected. |
| `window_hl_group` | `string` | `"NormalFloat"` | Highlight group mapped to the window's `Normal` highlight. |

#### Float Mode (`float_mode`)

| Option | Type | Default | Description |
| --- | --- | --- | --- |
| `float_mode.focusable` | `boolean` | `true` | Whether the float window takes focus on open in `"float"` mode (buffer-local playback keymaps are installed only then). `"background"` mode is always non-focusable, regardless of this setting. |
| `float_mode.border` | `string\|table` | `"none"` | Any Neovim floating window `border` value, applied in `"float"` mode only (background windows are borderless). |
| `float_mode.title` | `string` | `""` | Centered title displayed in `"float"` mode when `float_mode.border` is not `"none"`. |
| `float_mode.paused_title` | `string` | `" [PAUSED] "` | Centered title displayed while paused in `"float"` mode when `float_mode.border` is enabled. |

#### Background Mode (`background_mode`)

| Option | Type | Default | Description |
| --- | --- | --- | --- |
| `background_mode.adapt_syntax` | `boolean` | `true` | In `"background"` mode, adapt to underlying code via transparent passthrough: donut cells over code are blank so the native glyph (exact colors, cursor block intact) shows through. `false` draws the plain donut over everything. |
| `background_mode.winblend` | `integer` | `100` | Window transparency (`0`–`100`), applied when `mode == "background"`. With syntax adaptation on, values below `100` dim/hide the code underneath the blanked cells and trigger a warning. |
| `background_mode.corner` | `string` | `"center"` | Anchor position in `"background"` mode: `"center"`, `"top_left"`, `"top_right"`, `"bottom_left"`, or `"bottom_right"`. |
| `background_mode.offset_x` | `integer` | `2` | Horizontal margin from screen edges when `background_mode.corner` is not `"center"`. |
| `background_mode.offset_y` | `integer` | `1` | Vertical margin from screen edges when `background_mode.corner` is not `"center"`. |
| `background_mode.notify` | `boolean` | `true` | Master switch for **all** deeznuts.nvim notifications (INFO/WARN/ERROR, core and commands, both modes — palette/resize/fade/attach lines, usage errors, move edge warnings, and the float-mode move rejection). `false` silences the plugin entirely. |
| `background_mode.notification_duration` | `integer\|nil` | `10000` | How long (milliseconds) notifications stay on screen, passed as the `vim.notify` timeout on every plugin message (debounced ones included — evaluated at delivery). `nil` (or a non-positive/non-number value) passes no opts, so Neovim's default timeout applies. Note: a custom `vim.notify` replacement may ignore the timeout opt. |
| `background_mode.wrap` | `boolean` | `false` | `:Deeznuts move` edge behavior: `false` clamps at the screen edge (partial moves land on it) and warns; `true` wraps the overflow to the opposite edge. Bounds match corner positioning (bottom 2 rows stay clear). |
| `background_mode.scale` | `number\|nil` | `nil` | Background-only torus fill scale. `nil` inherits `size.scale`; float mode always uses `size.scale`. |
| `background_mode.margin_x` / `background_mode.margin_y` | `integer\|nil` | `nil` | Background-only inner padding per axis. `nil` inherits top-level `margin_x`/`margin_y`. |
| `background_mode.margin` | `integer\|table\|nil` | `nil` | Background-only padding shorthand (same forms as top-level `margin`), overriding the bg `margin_x`/`margin_y` resolution for that axis; `nil` inherits the top-level `margin`. |
| `background_mode.exclude_filetypes` | `string[]` | `{}` | Filetypes refused by *automatic* attach (`attach()` / `:Deeznuts attach` with no argument, which resolves to the current buffer's filetype). Config-only (no per-call attach opt); explicit `attach({ filetype = ... })` is never blocked. Empty and `deeznuts_window` filetypes are always refused automatically. |

#### Colors & Palettes

All color/palette options live under the top-level `colors` group. Palettes are palette specs in `colors.palette_presets`: the first entry is active on setup, and `:DeeznutsCycle palette` cycles through them in order. Each spec may carry `hl_groups` (highlight group names whose foreground colors form the palette stops) and/or `hex` (hex color strings, 3- or 6-digit, interpolated around a 360° cycle); within a spec the active mode starts at `hl_groups` when present (precedence), otherwise `hex`, and `:DeeznutsToggle colorscheme` flips between them. A spec with neither list renders monochrome using `window_hl_group`. When `colors.palette_presets` is `nil`/empty, a built-in default spec is used as the sole (first) palette: `hl_groups = { "Function", "Keyword", "Type" }` and `hex = { "#ff595e", "#ffca3a", "#1982c4" }`.

| Option | Type | Default | Description |
| --- | --- | --- | --- |
| `colors.palette_presets` | `table[]\|fun(): table[]\|nil` | `nil` | Palette specs cycled by `:DeeznutsCycle palette` / `cycle_palette()`. First entry is active on setup. Each spec: `{ name?, hl_groups?: string[], hex?: string[] }`. A function is re-evaluated on every use and may return the spec list or a single spec (e.g. to follow the current colorscheme); if it errors or returns nothing, the default spec is used (errors notify). `nil`/empty = built-in default spec (see above). |
| `colors.palette_speed` | `number` | `4.0` | Palette-loop rotation speed in degrees per frame. |
| `colors.palette_spread` | `number` | `3.5` | Palette-loop spread in degrees per column (and half that per row). |
| `colors.palette_steps` | `integer` | `60` | Number of prebuilt `DeeznutsPalette*` highlight groups around the palette loop (minimum `12`). |
| `colors.fade_level.initial` | `number` | `0.0` | Initial fade level for *visible donut glyphs only* (`0.0`–`1.0`): each palette color is blended toward the backdrop behind the glyphs (`Normal` bg in background mode, `window_hl_group` bg in float mode), approximating per-glyph alpha (Neovim has no per-cell alpha). `0.0` = opaque; `1.0` = fully invisible (no glyphs rendered at all, guaranteed regardless of theme/terminal bg). Requires a palette with `hl_groups` or `hex`. |
| `colors.fade_level.toggled` | `number` | `0.5` | Fade level applied when toggling fade on while `colors.fade_level.initial` is `0` (via `:DeeznutsToggle fade_level`). |

### Custom Palette Presets Example

```lua
require("deeznuts").setup({
 mode = "float",
 float_mode = { border = "rounded", title = " Deeznuts " },
 colors = {
  palette_presets = {
   {
    name = "Synthwave",
    hex = { "#ff2a6d", "#05d9e8", "#7700a6" },
    hl_groups = vim.NIL,
   },
   {
    name = "Syntax Theme",
    hex = vim.NIL,
    hl_groups = { "String", "Function", "Special" },
   },
  },
 },
})
```

> Note: A preset spec defines the whole palette: a missing `hex` or `hl_groups` field means that mode is unset for that spec (toggling to it warns and is a no-op).

## Lua API

```lua
local deeznuts = require("deeznuts")

deeznuts.setup(opts)       -- Configure defaults without starting
deeznuts.start(opts)       -- Start (or restart) the donut with optional overrides
deeznuts.stop()            -- Stop animation and close window/buffer
deeznuts.toggle(opts)      -- Toggle open/closed
deeznuts.pause()           -- Pause animation
deeznuts.resume()          -- Resume animation
deeznuts.toggle_pause()    -- Toggle pause state
deeznuts.step(n)           -- Advance n frames while paused (default 1; negative = back; window position unchanged)
deeznuts.resize(opts)      -- Update config and restart if currently running (explicit size.width/height become the preference size)
deeznuts.resize(factor)    -- Scale current size by a positive float factor (clamped to resize bounds)
deeznuts.resize(mode)      -- "smaller" | "bigger" (fixed config steps) | "default" (reset current size to preference)
deeznuts.set_palette(spec)     -- Apply { name?, hex?, hl_groups? } immediately
deeznuts.toggle_palette()      -- Toggle hl_groups/hex mode within current palette spec
deeznuts.cycle_palette(dir)    -- Cycle palette specs (default -> presets; dir 1|-1, default 1)
deeznuts.set_adapt_syntax(on)  -- Enable/disable transparent syntax adaptation (background)
deeznuts.toggle_adapt_syntax() -- Toggle background syntax adaptation on the fly
deeznuts.set_fade_level(level) -- Set visible-glyph fade 0..1 (0 = off), applies immediately
deeznuts.toggle_fade_level()   -- Toggle visible-glyph fade on/off (remembers level)
deeznuts.adjust_fade_level(d)  -- Step visible-glyph fade by delta (e.g. ±0.1, clamped)
deeznuts.attach(opts)     -- Attach to { bufnr?, filetype?, ...start_opts }, a filetype string,
                       -- or no argument (auto: current buffer's filetype unless excluded):
                       --   spin while a matching buffer is displayed, detach when it closes.
                       --   Always forces background mode (no mode attach option; opts.mode ignored).
                       --   e.g. dashboard-nvim: attach({ filetype = "dashboard" })
                       --        snacks.nvim:   attach({ filetype = "snacks_dashboard" })
                       --        neo-tree:      attach({ filetype = "neo-tree" }) (auto zindex-raised over its float)
deeznuts.detach()         -- Remove attachment (stops donut if auto-started)
deeznuts.is_attached()    -- -> boolean
deeznuts.cycle_corner(dir) -- Move donut to next/previous corner position (live, no restart); dir = "clockwise" (default) | "counter_clockwise"
deeznuts.set_corner(name) -- Move donut to a named position (live, no restart; clears free move position)
deeznuts.move(dir, cells) -- Background mode only: shift overlay by cells (default 1) in up|down|left|right; false in float mode
deeznuts.notify(msg, lvl) -- Plugin notification point (suppressed when background_mode.notify = false)
```
