local M = {}

local uv = vim.uv or vim.loop

local defaults = {
	-- Size & resizing: window size, donut scale, and the resize
	-- stepping/bounds (see M.resize / :DeeznutsCycle size) in one group.
	-- step_* are the fixed per-step deltas for smaller/bigger, min_* is a
	-- seen-able floor, and max_* defaults to the current allowed screen
	-- max. (background_mode.scale/margin_* still override scale/margins in
	-- background mode when set.)
	size = {
		width = 48,
		height = 20,
		scale = 0.85,
		step_width = 4,
		step_height = 2,
		min_width = 24,
		min_height = 12,
		max_width = nil, -- nil = columns - 4
		max_height = nil, -- nil = lines - 4
	},

	-- Rendering & animation
	fps = 24,
	speed_a = 0.07,
	speed_b = 0.03,
	k2 = 6,
	margin_x = 2,
	margin_y = 1,
	margin = nil,
	chars = ".,-~:;=!*#$@",
	-- Deadline scheduler with time-based motion; when a frame takes most of the
	-- frame budget for several frames in a row, temporarily sample the torus
	-- more sparsely (dynamic resolution) and restore full density when there
	-- is headroom again. Motion speed is wall-clock based, so a dropped or
	-- late frame slows nothing down -- it just resumes where it should be.
	dynamic_sampling = true,

	-- Performance optimizations.
	-- These optimizations target very low-resource devices (Raspberry Pi Zero,
	-- old laptops, 1-core VPS) while maintaining visual quality.
	performance = {
		-- Quality level (initial sampling density): "high", "low", "ultra-low"
		-- - quality: ~28k samples/frame (original full density), best for modern hardware
		-- - low: ~17.5k samples/frame (38% reduction), best for old laptops (default)
		-- - ultra-low: ~12k samples/frame (58% reduction), best for RPi Zero / Termux
		quality = "low",

		-- Use reciprocal LUT for fast 1/z (5-10x faster than division)
		-- Memory cost: +5KB. Disable only if LUT artifacts are visible (rare).
		use_reciprocal_lut = true,

		-- Early viewport culling: skip samples that can't reach the viewport
		-- Saves 30-40% of off-screen samples. Zero memory cost.
		early_culling = true,
	},

	-- Window & positioning
	-- "float" (default; centered interactive float) or "background"
	-- (non-focusable overlay window; see the mode groups below)
	mode = "float",
	-- Window stacking order. nil = mode default (5 background / 50 float).
	-- Set above a host float's zindex (e.g. neo-tree float) to stay visible
	-- over it; attach() also auto-raises above a floating target window when
	-- this is left nil.
	zindex = nil,
	window_hl_group = "NormalFloat",

	-- Float mode only (mode = "float"; background mode is always
	-- non-focusable and borderless)
	float_mode = {
		-- Whether the float takes focus on open (buffer-local playback
		-- keymaps are installed only when focusable).
		focusable = true,
		border = "none",
		title = "",
		paused_title = " [PAUSED] ",
	},

	-- Colors & palettes: every color/palette option lives in this one
	-- group. Palettes are defined by palette_presets specs (each may
	-- carry hl_groups and/or hex lists); the first entry is active on
	-- setup. With no presets configured, a built-in default spec is
	-- used (hl_groups { "Function", "Keyword", "Type" } + hex 3-stop).
	colors = {
		-- Palette specs cycled by M.cycle_palette(); may also be a
		-- function returning the list (or a single spec), re-evaluated
		-- on each use so it can follow dynamic state (e.g. colorscheme).
		palette_presets = nil,
		palette_speed = 4.0, -- palette-loop degrees per frame (360 deg = full cycle)
		palette_spread = 3.5, -- palette-loop degrees per column across the donut
		palette_steps = 60, -- number of prebuilt highlight groups around the palette loop

		-- Glyph fade (baked into the palette colors)
		-- Fade for visible donut glyphs only (spaces/cursor unaffected), as an
		-- alpha approximation: each palette color is blended toward the
		-- background color (window_hl_group/Normal bg). 0.0 = opaque (default),
		-- 1.0 = fully blended into the background (invisible).
		fade_level = {
			initial = 0.0, -- initial fade level applied at start (0..1)
			-- Level applied when toggling fade ON while initial
			-- is 0 (via :DeeznutsToggle fade_level / toggle_fade_level()).
			toggled = 0.5,
		},
	},

	-- Background mode only (mode = "background", e.g. via :Deeznuts background_mode)
	background_mode = {
		-- In "background" mode, adapt overlapping cells to the underlying code:
		-- donut cells over code are blank, letting the real buffer glyph with
		-- its exact native colors show through the float (transparent
		-- passthrough; see winblend below). There is deliberately no
		-- copy-and-tint rendering -- it cost a Treesitter/extmark/syntax color
		-- walk on every underlay rebuild for a worse result. Set false to draw
		-- the plain donut over everything.
		adapt_syntax = true,
		-- With syntax adaptation on (background mode), cells over code are
		-- blanked so the native glyph shows through, which needs a fully
		-- transparent float background to stay readable.
		winblend = 100,
		-- "center", "bottom_right", "top_right", "bottom_left", "top_left"
		corner = "center",
		-- Outer offset from screen edges (used for corner positions; ignored when corner == "center")
		offset_x = 2,
		offset_y = 1,
		-- Master switch for *all* deeznuts.nvim notifications (core + commands,
		-- every level): false silences palette/resize/fade/attach/usage lines,
		-- move edge warnings, and the float-mode move rejection alike.
		notify = true,
		-- How long notifications stay on screen (milliseconds), passed as
		-- the vim.notify timeout on every plugin message. nil = fall back
		-- to Neovim's default timeout (no opts passed).
		notification_duration = 10000,
		-- Move wrapping: false clamps at the screen edge and warns; true wraps
		-- the overflow around to the opposite edge. Bounds match corner
		-- positioning (the bottom 2 rows -- statusline/cmdline -- stay clear).
		wrap = false,
		-- No move keymaps are installed by the plugin: bind any keys you
		-- like to :Deeznuts move <dir> [cells] (or M.move) yourself, e.g.
		-- vim.keymap.set("n", "<A-Up>", "<cmd>Deeznuts move up<CR>").
		-- Rendering overrides for background mode. nil (the default) means
		-- "inherit the top-level value", so a bg-specific scale/margins only
		-- take effect when explicitly set here; float mode always uses the
		-- top-level scale/margin_x/margin_y/margin.
		scale = nil,
		margin_x = nil,
		margin_y = nil,
		margin = nil,
		-- Filetypes excluded from *automatic* attach (no-arg attach() /
		-- :Deeznuts attach with no argument resolves to the current buffer's
		-- filetype). Attachment always runs in background mode, hence this
		-- lives here. Explicit attach({ filetype = ... }) is never blocked
		-- by this list. Empty and "deeznuts_window" filetypes are always
		-- refused. (Config-only: there is no per-call attach opt for this.)
		exclude_filetypes = {},
	},
}

local state = {
	buf = nil,
	win = nil,
	timer = nil,
	ns_id = vim.api.nvim_create_namespace("deeznuts_palette"),
	aug_id = vim.api.nvim_create_augroup("DeeznutsNvimAutocmds", { clear = true }),
	A = 0,
	B = 0,
	hue = 0,
	paused = false,
	-- Size state, tracked separately: the preference is the last explicit
	-- setup/start width+height; the current size is the preference after
	-- smaller/bigger/factor resizes. start()/toggle-show adopt the current
	-- size unless explicit width/height opts are given (which then become
	-- the new preference). See M.resize.
	size_preference = { width = 48, height = 20 },
	size_current = { width = 48, height = 20 },
	-- Free background-mode position ({ row, col } 0-based) set by M.move;
	-- nil = derive from background_mode.corner/offsets (or center). Cleared by
	-- set_corner()/cycle_corner() and explicit corner start opts; persists
	-- across stop/start (hide/show) like size_current.
	position_current = nil,
	palette_spec_idx = 0,
	-- Palette axes: cycle_palette() moves between palette_presets specs
	-- (first entry is the default); toggle_palette() flips this active
	-- mode ("hl_groups" or "hex") within the current spec. The current
	-- spec's lists live in config.colors.hl_groups/hex (runtime fields
	-- populated by applying a spec); only the active mode's list renders.
	palette_mode = "hl_groups",
	frame_tick = 0,
	hl_names = {},
	underlay = nil,
	underlay_dirty = true,
	underlay_version = 0,
	underlay_sig = "",
	row_pure_ver = {},
	-- Smoothness engine: reusable render scratch (no per-frame allocation),
	-- differential plain-path rendering, deadline-scheduler bookkeeping.
	scratch = { output = {}, zbuffer = {}, hl = {}, lum = {} },
	buf_rows = 0,
	prev_plain_lines = {},
	prev_plain_runs = {},
	prev_plain_w = 0,
	prev_plain_h = 0,
	sample_stride = 1,
	frame_ema_ms = nil,
	adapt_bad = 0,
	adapt_good = 0,
	adapt_cooldown = 0,
	next_deadline = nil,
	last_fire_at = nil,
	-- Screen cell (1-based index + 0-based row) of the real cursor when it
	-- sits under the donut float, so that one cell can be drawn as a proper
	-- Cursor block instead of a donut glyph/blank.
	cursor_cell = nil,
	cursor_row = nil,
	-- Glyph fade toggle state: nil = derive from colors.fade_level.initial (>0 = on)
	fade_enabled = nil,
	-- Background color the current palette fade was baked against; the frame
	-- loop polls it (~1/sec) so live background changes re-blend the glyphs.
	fade_bg_used = nil,
	-- Attach state (see M.attach): { bufnr?, filetype?, opts, active_buf? }
	attach = nil,
	attach_aug_id = nil,
	config = vim.deepcopy(defaults),
}

local sin, cos, floor = math.sin, math.cos, math.floor

-- ============================================================================
-- ULTRA-LOW-RESOURCE OPTIMIZATION LAYER
-- ============================================================================
-- Reciprocal LUT for fast 1/z approximation (eliminates expensive divisions)
-- Range: z in [3.0, 12.0] with step 0.015 -> ~600 entries (~5KB memory)
local reciprocal_lut = {}
local lut_min_z, lut_max_z, lut_step = 3.0, 12.0, 0.015
local lut_inv_step = 1.0 / lut_step -- Precompute for faster indexing
local lut_size = 0

local function build_reciprocal_lut()
	if lut_size > 0 then
		return
	end
	local z = lut_min_z
	local idx = 1
	while z <= lut_max_z do
		reciprocal_lut[idx] = 1.0 / z
		z = z + lut_step
		idx = idx + 1
	end
	lut_size = idx - 1
end

-- Fast 1/z lookup with linear interpolation (~5-10x faster than division)
local function fast_reciprocal(z)
	-- Clamp to LUT range
	if z < lut_min_z then
		return 1.0 / lut_min_z
	elseif z > lut_max_z then
		return 1.0 / lut_max_z
	end

	-- Compute fractional index
	local idx_f = (z - lut_min_z) * lut_inv_step + 1
	local idx = floor(idx_f)

	if idx >= lut_size then
		return reciprocal_lut[lut_size]
	end

	-- Linear interpolation between two LUT entries
	local frac = idx_f - idx
	local v1 = reciprocal_lut[idx]
	local v2 = reciprocal_lut[idx + 1] or v1
	return v1 + (v2 - v1) * frac
end

local function has_border(cfg)
	if cfg.mode == "background" then
		return false
	end
	local fopts = cfg.float_mode
	local border = type(fopts) == "table" and fopts.border or nil
	return border ~= nil and border ~= "none"
end

local function hex_to_rgb(hex)
	local cleaned = tostring(hex):gsub("^#", "")
	if #cleaned == 3 then
		cleaned = cleaned:sub(1, 1):rep(2) .. cleaned:sub(2, 2):rep(2) .. cleaned:sub(3, 3):rep(2)
	end
	local num = tonumber(cleaned, 16) or 0xffffff
	local r = floor(num / 0x10000) % 0x100
	local g = floor(num / 0x100) % 0x100
	local b = num % 0x100
	return r, g, b
end

local function rgb_to_hex(r, g, b)
	return string.format("#%02x%02x%02x", r, g, b)
end

---Resolves a highlight group name to its foreground { r, g, b } color, following links.
---@param hl_name string
---@return table? rgb
local function hl_to_rgb(hl_name)
	if type(hl_name) ~= "string" or hl_name == "" then
		return nil
	end
	local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = hl_name, link = false })
	if not ok or not hl then
		return nil
	end
	local fg = hl.fg
	if type(fg) == "number" then
		local r = floor(fg / 0x10000) % 0x100
		local g = floor(fg / 0x100) % 0x100
		local b = fg % 0x100
		return { r, g, b }
	end
	return nil
end

---Resolves a highlight group's background { r, g, b } color.
---@param hl_name string
---@return table? rgb
local function hl_to_bg_rgb(hl_name)
	if type(hl_name) ~= "string" or hl_name == "" then
		return nil
	end
	local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = hl_name, link = false })
	if not ok or not hl then
		return nil
	end
	local bg = hl.bg
	if type(bg) == "number" then
		local r = floor(bg / 0x10000) % 0x100
		local g = floor(bg / 0x100) % 0x100
		local b = bg % 0x100
		return { r, g, b }
	end
	return nil
end

---Background color visible donut glyphs fade toward. This must match what
---is actually *behind* the glyphs: in background mode the transparent float
---sits over the editor, so the backdrop is Normal's bg (NormalFloat's bg is
---often tinted differently and would leave a visible silhouette); in float
---mode the backdrop is the window's own window_hl_group bg. Falls back to the other
---group, then black.
local function resolve_background_rgb(cfg)
	if cfg.mode == "background" then
		return hl_to_bg_rgb("Normal") or hl_to_bg_rgb(cfg.window_hl_group) or { 0, 0, 0 }
	end
	return hl_to_bg_rgb(cfg.window_hl_group) or hl_to_bg_rgb("Normal") or { 0, 0, 0 }
end

local function clamp01(x)
	return math.max(0, math.min(1, tonumber(x) or 0))
end

-- Background-mode-only options (cfg.background_mode). Returns the live nested table
-- when present (the common case) so mutators (set_corner / set_adapt_syntax)
-- write through to config; otherwise a fresh table with the defaults.
local function background_mode_options(cfg)
	local bgm = cfg and cfg.background_mode
	if type(bgm) == "table" then
		return bgm
	end
	return vim.deepcopy(defaults.background_mode)
end

local function bg_adapt_enabled(cfg)
	return background_mode_options(cfg).adapt_syntax ~= false
end

-- Size-group options (cfg.size), same live-table pattern as bg/float-mode
-- options: readers use size_options, writers use ensure_size_options.
local function size_options(cfg)
	local sopts = cfg and cfg.size
	if type(sopts) == "table" then
		return sopts
	end
	return vim.deepcopy(defaults.size)
end

local function ensure_size_options(cfg)
	if type(cfg.size) ~= "table" then
		cfg.size = vim.deepcopy(defaults.size)
	end
	return cfg.size
end

-- Colors-group options (cfg.colors), same live-table pattern as
-- size_options/ensure_size_options: readers use colors_options, writers
-- (set_palette, set_fade_level) use ensure_colors_options.
local function colors_options(cfg)
	local copts = cfg and cfg.colors
	if type(copts) == "table" then
		return copts
	end
	return vim.deepcopy(defaults.colors)
end

local function ensure_colors_options(cfg)
	if type(cfg.colors) ~= "table" then
		cfg.colors = vim.deepcopy(defaults.colors)
	end
	return cfg.colors
end

-- Nested fade_level subgroup (cfg.colors.fade_level), same live-table
-- pattern: readers use fade_level_options, writers (set_fade_level) use
-- ensure_fade_level_options.
local function fade_level_options(cfg)
	local fl = colors_options(cfg).fade_level
	if type(fl) == "table" then
		return fl
	end
	return vim.deepcopy(defaults.colors.fade_level)
end

local function ensure_fade_level_options(cfg)
	local copts = ensure_colors_options(cfg)
	if type(copts.fade_level) ~= "table" then
		copts.fade_level = vim.deepcopy(defaults.colors.fade_level)
	end
	return copts.fade_level
end

-- start()/resize() opts sugar: top-level width/height/scale keys map into
-- opts.size (explicit opts.size.* wins). Returns a shallow copy when sugar
-- is present so the caller's table is never mutated.
local function normalize_size_sugar(opts)
	if type(opts) ~= "table" then
		return opts
	end
	if opts.width == nil and opts.height == nil and opts.scale == nil then
		return opts
	end
	opts = vim.tbl_extend("force", {}, opts)
	if type(opts.size) ~= "table" then
		opts.size = {}
	end
	for _, k in ipairs({ "width", "height", "scale" }) do
		if opts[k] ~= nil then
			if opts.size[k] == nil then
				opts.size[k] = opts[k]
			end
			opts[k] = nil
		end
	end
	return opts
end

-- Torus scale for this frame: background_mode.scale wins in background mode when
-- set, otherwise the top-level scale (so existing top-level-only setups
-- render identically in both modes).
local function effective_scale(cfg)
	if cfg.mode == "background" then
		local s = background_mode_options(cfg).scale
		if s ~= nil then
			return s
		end
	end
	return size_options(cfg).scale
end

---Central notification point: every deeznuts.nvim message (INFO/WARN/ERROR,
---core and commands) goes through here so `background_mode.notify = false` silences
---the plugin entirely. Defaults to true when unset. The display duration
---comes from background_mode.notification_duration (ms, passed as the
---vim.notify timeout); when unset/invalid, no opts are passed and
---Neovim's default timeout applies.
local function notify(msg, level)
	local bm = background_mode_options(state.config)
	if bm.notify == false then
		return
	end
	local dur = bm.notification_duration
	if type(dur) == "number" and dur > 0 then
		vim.notify(msg, level, { timeout = dur })
	else
		vim.notify(msg, level)
	end
end

M.notify = notify

-- Debounced notifications for rapidly-repeatable ops (resize steps, corner
-- cycling, move edge hits): each call resets that key's 250ms timer, so a burst collapses
-- into a single notification carrying the latest message once things settle.
-- Keys are independent ("resize" vs "position" never swallow each other).
-- The background_mode.notify gate is evaluated at delivery time via notify().
local notify_debounce_timers = {}
local NOTIFY_DEBOUNCE_MS = 250
local function notify_debounced(key, msg, level)
	local old = notify_debounce_timers[key]
	if old then
		old:stop()
		if not old:is_closing() then
			old:close()
		end
		notify_debounce_timers[key] = nil
	end
	local t = uv.new_timer()
	if not t then
		notify(msg, level)
		return
	end
	notify_debounce_timers[key] = t
	t:start(
		NOTIFY_DEBOUNCE_MS,
		0,
		vim.schedule_wrap(function()
			if notify_debounce_timers[key] == t then
				notify_debounce_timers[key] = nil
			end
			pcall(function()
				if not t:is_closing() then
					t:close()
				end
			end)
			notify(msg, level)
		end)
	)
end

-- Moves (M.move destinations).
local move_directions = { "up", "down", "left", "right" }

-- Float-mode-only options (cfg.float_mode), same live-table pattern as
-- background_mode_options: mutators/callers read through here, never a stale copy.
local function float_mode_options(cfg)
	local fopts = cfg and cfg.float_mode
	if type(fopts) == "table" then
		return fopts
	end
	return { focusable = true, border = "none", title = "", paused_title = " [PAUSED] " }
end

---Effective glyph fade level (0 = opaque). Explicit toggle-off wins;
---otherwise a positive fade_level.initial is the level, and a toggled-on
---state with initial == 0 uses fade_level.toggled.
local function effective_fade_level(cfg)
	if state.fade_enabled == false then
		return 0
	end
	local fl = fade_level_options(cfg)
	local lvl = clamp01(fl.initial)
	if lvl > 0 then
		return lvl
	end
	if state.fade_enabled == true then
		return clamp01(fl.toggled)
	end
	return 0
end

local function lerp_rgb(c1, c2, t)
	local r = floor(c1[1] + (c2[1] - c1[1]) * t + 0.5)
	local g = floor(c1[2] + (c2[2] - c1[2]) * t + 0.5)
	local b = floor(c1[3] + (c2[3] - c1[3]) * t + 0.5)
	return math.max(0, math.min(255, r)), math.max(0, math.min(255, g)), math.max(0, math.min(255, b))
end

---Samples an RGB color across a closed loop of N stops around 360 degrees.
---@param deg number Angle in [0, 360)
---@param palette? table[] Array of { r, g, b } stops
---@return integer r, integer g, integer b
local function sample_palette_color(deg, palette)
	local angle = deg % 360
	if palette and #palette >= 2 then
		local n = #palette
		local seg_span = 360 / n
		local seg = floor(angle / seg_span) % n + 1
		local next_seg = (seg % n) + 1
		local t = (angle % seg_span) / seg_span
		return lerp_rgb(palette[seg], palette[next_seg], t)
	elseif palette and #palette == 1 then
		local c = palette[1]
		return c[1], c[2], c[3]
	end
	return 0, 0, 0
end

---Builds highlight groups from the active palette list
---(`colors[state.palette_mode]`: hl_groups names or hex strings).
---@param cfg table
---@return string[] names
local function ensure_palette_highlights(cfg)
	local copts = colors_options(cfg)
	local steps = math.max(12, floor(copts.palette_steps or defaults.colors.palette_steps))
	local names = {}
	local step_deg = 360 / steps

	local palette = nil
	local active = copts[state.palette_mode] --[[@as string[]|nil]]
	if type(active) == "table" and #active > 0 then
		local resolved = {}
		if state.palette_mode == "hex" then
			for _, hex in ipairs(active) do
				table.insert(resolved, { hex_to_rgb(hex) })
			end
		else
			for _, grp in ipairs(active) do
				local rgb = hl_to_rgb(grp)
				if rgb then
					table.insert(resolved, rgb)
				end
			end
		end
		if #resolved > 0 then
			palette = resolved
		end
	end

	-- Visible-glyph fade: blend every palette color toward the background.
	-- Baked into the DeeznutsPalette* definitions, so toggling only redefines
	-- those groups (spaces and the Cursor cell are unaffected).
	local fade = effective_fade_level(cfg)
	local fade_bg = fade > 0 and resolve_background_rgb(cfg) or nil
	state.fade_bg_used = fade_bg and { fade_bg[1], fade_bg[2], fade_bg[3] } or nil

	-- No hl_groups/hex palette configured (or none resolved): no groups,
	-- so the donut renders monochrome via window_hl_group.
	if not palette then
		return names
	end

	-- At fade 1.0 glyphs are not rendered at all (see render_frame); drop
	-- bold here too so no bold-bright terminal quirk can resurrect them.
	local bold = fade < 1.0 or nil
	for i = 0, steps - 1 do
		local deg = i * step_deg
		local r, g, b = sample_palette_color(deg, palette)
		if fade_bg then
			r, g, b = lerp_rgb({ r, g, b }, fade_bg, fade)
		end
		local hl_name = "DeeznutsPalette" .. i
		vim.api.nvim_set_hl(0, hl_name, { fg = rgb_to_hex(r, g, b), bold = bold })
		names[i + 1] = hl_name
	end

	return names
end

local function has_color_animation(cfg)
	local active = colors_options(cfg)[state.palette_mode] --[[@as string[]|nil]]
	return type(active) == "table" and #active > 0
end

local function resolve_margins(cfg)
	-- Per-field: background_mode.margin_x/y/margin override the top-level values in
	-- background mode only when set (nil = inherit, as with effective_scale).
	local mx, my, margin = cfg.margin_x, cfg.margin_y, cfg.margin
	if cfg.mode == "background" then
		local bgm = background_mode_options(cfg)
		if bgm.margin_x ~= nil then
			mx = bgm.margin_x
		end
		if bgm.margin_y ~= nil then
			my = bgm.margin_y
		end
		if bgm.margin ~= nil then
			margin = bgm.margin
		end
	end
	mx = mx or 0
	my = my or 0

	if type(margin) == "number" then
		mx = margin
		my = margin
	elseif type(margin) == "table" then
		mx = margin.x or margin.left or margin.right or mx
		my = margin.y or margin.top or margin.bottom or my
	end

	return math.max(0, floor(mx)), math.max(0, floor(my))
end

-- Precomputed torus sample geometry. The (theta, phi) sample grid and its
-- sin/cos values never change between frames -- only the rotation does -- so
-- computing ~28k sin/cos pairs per frame was pure waste (and GC/timer jitter).
-- Built once, lazily, by walking the exact same numeric-for sequences the
-- renderer used to walk every frame, so every cached value is bit-identical.
local sample_theta_cos, sample_theta_sin, sample_circle_x, sample_circle_y
local sample_phi_cos, sample_phi_sin
local sample_n_theta, sample_n_phi = 0, 0

-- Quality-aware sample table builder with configurable density
local function ensure_sample_tables()
	if sample_n_theta > 0 then
		return
	end

	-- Read quality level from config (default to "low" / level 2;
	-- unknown values also fall back to "low")
	local quality = state.config.performance and state.config.performance.quality or "low"
	local quality_level = 2 -- low
	if quality == "ultra-low" then
		quality_level = 1
	elseif quality == "high" then
		quality_level = 3
	end

	-- Quality-dependent sampling density
	local theta_step, phi_step
	if quality_level == 1 then
		theta_step = 0.11 -- ~57 samples (was 90)
		phi_step = 0.030 -- ~209 samples (was 314)
	elseif quality_level == 2 then
		theta_step = 0.09 -- ~70 samples
		phi_step = 0.025 -- ~251 samples
	else
		theta_step = 0.07 -- ~90 samples (original)
		phi_step = 0.02 -- ~314 samples (original)
	end

	sample_theta_cos, sample_theta_sin, sample_circle_x, sample_circle_y = {}, {}, {}, {}
	local i = 0
	local theta = 0
	while theta <= 6.283185 do
		i = i + 1
		local costheta, sintheta = cos(theta), sin(theta)
		sample_theta_cos[i] = costheta
		sample_theta_sin[i] = sintheta
		sample_circle_x[i] = 2 + 1 * costheta -- R2 + R1 * costheta (R1=1, R2=2)
		sample_circle_y[i] = 1 * sintheta -- R1 * sintheta
		theta = theta + theta_step
	end
	sample_n_theta = i

	sample_phi_cos, sample_phi_sin = {}, {}
	local j = 0
	local phi = 0
	while phi <= 6.283185 do
		j = j + 1
		sample_phi_cos[j] = cos(phi)
		sample_phi_sin[j] = sin(phi)
		phi = phi + phi_step
	end
	sample_n_phi = j

	-- Build reciprocal LUT on first sample table build
	build_reciprocal_lut()
end

-- Luminance chars are split into single-byte strings once per distinct ramp
-- instead of paying for a substring on every winning sample of every frame.
local char_cache_str = nil
local char_cache_arr = {}
local function get_char_table(chars)
	if chars ~= char_cache_str then
		char_cache_str = chars
		char_cache_arr = {}
		for i = 1, #chars do
			char_cache_arr[i] = chars:sub(i, i)
		end
	end
	return char_cache_arr
end

local function render_frame(width, height, A, B, hue, cfg, colorize, stride)
	ensure_sample_tables()
	stride = stride or 1
	local size = width * height
	-- Reused scratch buffers: allocating three size-wide tables per frame at
	-- 80x80 (and the GC pressure that comes with it) is a classic hitch source.
	local output = state.scratch.output
	local zbuffer = state.scratch.zbuffer
	local hl_grid = state.scratch.hl
	local lum_grid = state.scratch.lum

	for i = 1, size do
		output[i] = " "
		zbuffer[i] = 0
		hl_grid[i] = 0
		lum_grid[i] = 0
	end

	-- 100% glyph fade means *no glyphs*: returning the blank frame
	-- here guarantees invisibility regardless of the actual backdrop color
	-- (e.g. a transparent-terminal colorscheme whose bg can't be resolved),
	-- and is also the fastest possible frame. The cursor cell in background
	-- mode is drawn separately by the compositor and still shows.
	if effective_fade_level(cfg) >= 1.0 then
		return output, hl_grid, lum_grid
	end

	local mx, my = resolve_margins(cfg)
	local draw_w = math.max(4, width - mx * 2)
	local draw_h = math.max(4, height - my * 2)

	local sinA, cosA = sin(A), cos(A)
	local sinB, cosB = sin(B), cos(B)

	local R1 = 1
	local R2 = 2
	local K2 = cfg.k2

	local max_extent = (R1 + R2) * 1.45
	local fill = math.max(0.1, math.min(1.0, effective_scale(cfg)))

	local K1_x = (draw_w * 0.5 * K2 * fill) / max_extent
	local K1_y = (draw_h * 0.5 * K2 * fill) / (max_extent * 0.5)
	local K1 = math.min(K1_x, K1_y)

	local char_table = get_char_table(cfg.chars)
	local char_len = #cfg.chars
	local steps = #state.hl_names
	local palette_spread = colors_options(cfg).palette_spread or defaults.colors.palette_spread
	local palette_spread_half = palette_spread * 0.5
	-- Hoisted per-frame constants (identical values, computed once, not per sample).
	local half_w = width / 2
	local half_h = height / 2
	local k1_half = K1 * 0.5
	local sinA_sinB = sinA * sinB
	local sinA_cosB = sinA * cosB

	local min_x = math.min(width, mx + 1)
	local max_x = math.max(min_x, width - mx)
	local min_y = math.min(height, my + 1)
	local max_y = math.max(min_y, height - my)

	-- Check if optimizations are enabled
	local use_lut = state.config.performance and state.config.performance.use_reciprocal_lut ~= false
	local use_culling = state.config.performance and state.config.performance.early_culling ~= false

	for ti = 1, sample_n_theta, stride do
		local costheta, sintheta = sample_theta_cos[ti], sample_theta_sin[ti]
		local circlex = sample_circle_x[ti]
		local circley = sample_circle_y[ti]
		local x_const = circley * cosA * sinB
		local y_const = circley * cosA * cosB
		local z_const = K2 + circley * sinA
		local l_const = -sinA * sintheta + cosB * cosA * sintheta
		local cosA_circlex = cosA * circlex

		-- OPTIMIZATION: Hoist luminance and position sub-terms (per-theta constants)
		-- These only depend on theta, not phi, so computing them once per outer
		-- iteration saves 8 multiplies per inner iteration (314 times per theta)
		local L_base = -cosA * costheta
		local L_sinB_term = costheta * sinB
		local L_sinA_cosB_term = -cosB * costheta * sinA

		local x_cosB_term = circlex * cosB
		local x_sinA_sinB_term = circlex * sinA_sinB
		local y_sinB_term = circlex * sinB
		local y_sinA_cosB_term = -circlex * sinA_cosB

		for pi = 1, sample_n_phi, stride do
			local cosphi, sinphi = sample_phi_cos[pi], sample_phi_sin[pi]

			-- Backface cull first: luminance needs no projection, so the ~half
			-- of samples facing away skip the division and both floors entirely.
			-- OPTIMIZATION: Use hoisted sub-terms
			local L = cosphi * L_sinB_term + L_base * sinphi + l_const + L_sinA_cosB_term * sinphi

			if L > 0 then
				-- OPTIMIZATION: Use hoisted sub-terms for position calculation
				local x = x_cosB_term * cosphi + x_sinA_sinB_term * sinphi - x_const
				local y = y_sinB_term * cosphi + y_sinA_cosB_term * sinphi + y_const
				local z = z_const + cosA_circlex * sinphi

				-- OPTIMIZATION: Fast reciprocal via LUT (5-10x faster than division)
				local ooz
				if use_lut then
					ooz = fast_reciprocal(z)
				else
					ooz = 1 / z
				end

				-- OPTIMIZATION: Early viewport culling before expensive floor operations
				-- Quick bounding-sphere test: if the sample's projection can't possibly
				-- reach the viewport, skip the floor(), clipping, and array writes
				local xp, yp
				if use_culling then
					-- Approximate projected center with margin
					local max_offset = 3.5 * K1 * ooz -- Torus max radius projection
					local xp_approx = half_w + K1 * ooz * x
					local yp_approx = half_h - k1_half * ooz * y

					-- AABB test: skip if definitely outside viewport
					if
						xp_approx + max_offset < min_x
						or xp_approx - max_offset > max_x
						or yp_approx + max_offset < min_y
						or yp_approx - max_offset > max_y
					then
						goto continue_phi -- Skip to next phi iteration
					end

					-- Passed culling: compute exact projection
					xp = floor(xp_approx)
					yp = floor(yp_approx)
				else
					-- No culling: compute projection directly
					xp = floor(half_w + K1 * ooz * x)
					yp = floor(half_h - k1_half * ooz * y)
				end

				if xp >= min_x and xp <= max_x and yp >= min_y and yp <= max_y then
					local idx = xp + (yp - 1) * width
					if ooz > zbuffer[idx] then
						zbuffer[idx] = ooz
						local lum_norm = L * 0.70710678
						if lum_norm > 1.0 then
							lum_norm = 1.0
						end
						local lum_idx = floor(lum_norm * char_len) + 1
						if lum_idx < 1 then
							lum_idx = 1
						elseif lum_idx > char_len then
							lum_idx = char_len
						end
						output[idx] = char_table[lum_idx] or ""
						lum_grid[idx] = lum_norm

						if colorize and steps > 0 then
							local cell_deg = (hue + xp * palette_spread + yp * palette_spread_half) % 360
							local hl_idx = floor((cell_deg / 360) * steps) + 1
							if hl_idx < 1 then
								hl_idx = 1
							elseif hl_idx > steps then
								hl_idx = steps
							end
							hl_grid[idx] = hl_idx
						end
					end
				end
			end
			::continue_phi:: -- Label for early culling goto (Lua 5.2+)
		end
	end

	return output, hl_grid, lum_grid
end

local function utf8_char_bytes(b)
	if b < 0x80 then
		return 1
	elseif b < 0xE0 then
		return 2
	elseif b < 0xF0 then
		return 3
	end
	return 4
end

local function compute_viewport_sig()
	local parts = {}
	for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
		if w ~= state.win and vim.api.nvim_win_is_valid(w) then
			local info = vim.fn.getwininfo(w)[1]
			if info then
				local tick = vim.api.nvim_buf_is_valid(info.bufnr) and vim.b[info.bufnr].changedtick or 0
				parts[#parts + 1] = table.concat({
					w,
					info.bufnr,
					tick,
					info.topline,
					info.leftcol or 0,
					info.winrow,
					info.wincol,
					info.width,
					info.height,
				}, ":")
			end
		end
	end
	return table.concat(parts, ";")
end

---Builds an occupancy cache of underlying windows beneath the donut float:
---which screen cells hold non-space text (and their chars/widths, needed for
---alignment and the cursor cell). Colors are never resolved -- the native
---glyphs show through the transparent float as-is.
---@param width integer
---@param height integer
---@return table underlay
local function build_underlay_cache(width, height)
	local chars = {}
	local widths = {}
	local protected = {}
	local cache = {
		chars = chars,
		widths = widths,
		protected = protected,
	}

	if not state.win or not vim.api.nvim_win_is_valid(state.win) then
		return cache
	end

	local d_info = vim.fn.getwininfo(state.win)[1]
	if not d_info then
		return cache
	end

	local d_row1 = d_info.winrow
	local d_col1 = d_info.wincol
	local d_row_end = d_row1 + height - 1
	local d_col_end = d_col1 + width - 1

	-- Marks a screen rect (1-based inclusive, clamped to the donut float) as
	-- protected: the compositor blanks donut glyphs there. Used for every
	-- piece of window chrome that carries foreground content -- line numbers
	-- / signs / fold gutter, winbar, statusline, split separators -- so those
	-- highlights always win over donut glyphs. Background-only painting
	-- inside the text area (CursorLine, ColorColumn, ...) is not protected.
	local function mark_rect(r1, c1, r2, c2)
		local rr1, cc1 = math.max(r1, d_row1), math.max(c1, d_col1)
		local rr2, cc2 = math.min(r2, d_row_end), math.min(c2, d_col_end)
		if rr1 > rr2 or cc1 > cc2 then
			return
		end
		for r = rr1, rr2 do
			local base = (r - d_row1) * width
			for c = cc1, cc2 do
				protected[base + (c - d_col1) + 1] = true
			end
		end
	end

	local wins = {}
	for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
		if w ~= state.win and vim.api.nvim_win_is_valid(w) then
			local wcfg = vim.api.nvim_win_get_config(w)
			local z = (wcfg.relative == "") and 0 or (wcfg.zindex or 50)
			if wcfg.relative == "" or z < 5 then
				wins[#wins + 1] = { win = w, z = z }
			end
		end
	end
	table.sort(wins, function(a, b)
		return a.z < b.z
	end)

	for _, entry in ipairs(wins) do
		local w = entry.win
		local info = vim.fn.getwininfo(w)[1]
		if info and info.width > 0 and info.height > 0 then
			local w_top = info.winrow + (info.winbar or 0)
			local w_bot = info.winrow + info.height - 1
			local w_left = info.wincol + (info.textoff or 0)
			local w_right = info.wincol + info.width - 1

			-- Window chrome wins over donut glyphs (see mark_rect above).
			-- status_height rows sit just below the window's text height;
			-- the right separator column is at wincol+width.
			---@cast info table<string, any>
			local sh = info.status_height or 0
			if (info.textoff or 0) > 0 then
				mark_rect(w_top, info.wincol, w_bot, info.wincol + info.textoff - 1)
			end
			if (info.winbar or 0) > 0 then
				mark_rect(info.winrow, info.wincol, info.winrow + info.winbar - 1, w_right)
			end
			if sh > 0 then
				mark_rect(info.winrow + info.height, info.wincol, info.winrow + info.height + sh - 1, w_right)
			end
			mark_rect(
				info.winrow,
				info.wincol + info.width,
				info.winrow + info.height + sh - 1,
				info.wincol + info.width
			)

			if w_bot >= d_row1 and w_top <= d_row_end and w_right >= d_col1 and w_left <= d_col_end then
				local buf = info.bufnr
				if vim.api.nvim_buf_is_valid(buf) then
					local line_count = vim.api.nvim_buf_line_count(buf)
					local start_lnum = math.max(1, info.topline)
					local end_lnum = math.min(line_count, info.botline)

					if start_lnum <= end_lnum then
						local buf_lines = vim.api.nvim_buf_get_lines(buf, start_lnum - 1, end_lnum, false)
						local wrap = vim.wo[w].wrap
						local conceal = (vim.wo[w].conceallevel or 0) > 0
						local dispw_cache = {}
						local fold_states = {}

						vim.api.nvim_win_call(w, function()
							local lnum = start_lnum
							while lnum <= end_lnum do
								local fc = vim.fn.foldclosed(lnum)
								if fc > 0 then
									fold_states[lnum] = fc
									local f_end = vim.fn.foldclosedend(lnum)
									lnum = math.max(lnum + 1, f_end + 1)
								else
									lnum = lnum + 1
								end
							end
						end)

						for i, line in ipairs(buf_lines) do
							local lnum = start_lnum + i - 1
							local len = #line
							if len > 0 and not fold_states[lnum] then
								local skip_line = false
								local row_hint = nil
								local col_hint = nil

								if not wrap then
									local probe_b = math.min(len, (info.leftcol or 0) + 1)
									local sp = vim.fn.screenpos(w, lnum, probe_b)
									if sp.row == 0 then
										skip_line = true
									elseif sp.row > d_row_end then
										break
									elseif sp.row < d_row1 then
										skip_line = true
									elseif probe_b == 1 and not conceal then
										row_hint = sp.row
										col_hint = sp.col
									end
								else
									local sp_first = vim.fn.screenpos(w, lnum, 1)
									if sp_first.row > d_row_end then
										break
									end
									local sp_last = vim.fn.screenpos(w, lnum, len)
									if sp_last.row > 0 and sp_last.row < d_row1 then
										skip_line = true
									end
								end

								if not skip_line then
									local b = 1
									local cur_row = row_hint
									local cur_col = col_hint
									local prev_nonws_idx = nil
									local pending_space_idx = nil

									while b <= len do
										local blen = utf8_char_bytes(line:byte(b))
										local ch = line:sub(b, math.min(len, b + blen - 1))
										local srow, scol

										if cur_row and cur_col and blen == 1 and ch ~= "\t" then
											srow = cur_row
											scol = cur_col
											cur_col = cur_col + 1
										else
											local sp = vim.fn.screenpos(w, lnum, b)
											srow = sp.row
											scol = sp.col
											if not wrap and not conceal and srow > 0 and blen == 1 and ch ~= "\t" then
												cur_row = srow
												cur_col = scol + 1
											else
												cur_row = nil
												cur_col = nil
											end
										end

										if srow > d_row_end then
											break
										end

										if
											srow >= d_row1
											and srow <= d_row_end
											and scol >= d_col1
											and scol <= d_col_end
										then
											local idx = (srow - d_row1) * width + (scol - d_col1 + 1)
											if ch ~= " " and ch ~= "\t" then
												if
													pending_space_idx
													and prev_nonws_idx
													and pending_space_idx == idx - 1
													and prev_nonws_idx == idx - 2
												then
													protected[pending_space_idx] = true
												end
												chars[idx] = ch
												if blen == 1 then
													widths[idx] = 1
												else
													local dw = dispw_cache[ch]
													if not dw then
														dw = math.max(1, vim.fn.strdisplaywidth(ch))
														dispw_cache[ch] = dw
													end
													widths[idx] = dw
												end
												prev_nonws_idx = idx
												pending_space_idx = nil
											elseif ch == " " then
												if prev_nonws_idx == idx - 1 then
													pending_space_idx = idx
												else
													pending_space_idx = nil
												end
											else
												pending_space_idx = nil
											end
										elseif srow >= d_row1 and scol > d_col_end and not wrap then
											break
										end

										b = b + blen
									end
								end
							end
						end
					end
				end
			end
		end
	end

	-- Editor-wide chrome: tabline (when shown) and the command-line row also
	-- win over donut glyphs.
	if vim.o.showtabline == 2 or (vim.o.showtabline == 1 and #vim.api.nvim_list_tabpages() > 1) then
		mark_rect(1, d_col1, 1, d_col_end)
	end
	mark_rect(vim.o.lines, d_col1, vim.o.lines, d_col_end)

	state.underlay_sig = compute_viewport_sig()
	return cache
end

local function apply_palette_extmarks(buf, width, height, output, hl_grid)
	state.row_pure_ver = {}
	-- The syntax-composited frame (if any) owned the buffer last: the plain
	-- differential cache is meaningless until a full plain frame lands.
	local diff_ok = state.prev_plain_h == height and state.prev_plain_w == width and state.buf_rows == height

	local lines = {}
	local runs_by_row = {}
	for row0 = 0, height - 1 do
		local row_offset = row0 * width
		local start_idx = row_offset + 1
		lines[row0 + 1] = table.concat(output, "", start_idx, start_idx + width - 1)

		-- Run-length encode this row's highlights once; the runs are both the
		-- extmarks to (re)create and the signature used to skip clean rows.
		local runs = nil
		local col = 0
		while col < width do
			local hl_idx = hl_grid[row_offset + col + 1]
			if hl_idx and hl_idx > 0 then
				local run_start = col
				while col < width and hl_grid[row_offset + col + 1] == hl_idx do
					col = col + 1
				end
				runs = runs or {}
				runs[#runs + 1] = run_start
				runs[#runs + 1] = col
				runs[#runs + 1] = hl_idx
			else
				col = col + 1
			end
		end
		runs_by_row[row0 + 1] = runs
	end

	-- A row is dirty when its text changed, or (text equal) its highlight
	-- runs changed -- e.g. the palette/cycle changed under identical shapes.
	-- Highlight *definitions* live in DeeznutsPalette*; redefining them (ColorScheme,
	-- palette cycle) needs no buffer writes at all, which this preserves.
	local dirty_rows, dirty_lines = {}, {}
	for row0 = 0, height - 1 do
		local r = row0 + 1
		local dirty = true
		if diff_ok and lines[r] == state.prev_plain_lines[r] then
			local prev, cur = state.prev_plain_runs[r], runs_by_row[r]
			if prev == nil and cur == nil then
				dirty = false
			elseif prev ~= nil and cur ~= nil and #prev == #cur then
				dirty = false
				for k = 1, #cur do
					if prev[k] ~= cur[k] then
						dirty = true
						break
					end
				end
			end
		end
		if dirty then
			dirty_rows[#dirty_rows + 1] = row0
			dirty_lines[#dirty_lines + 1] = lines[r]
		end
	end

	if #dirty_rows == 0 then
		return
	end

	if not diff_ok then
		vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
		vim.api.nvim_buf_clear_namespace(buf, state.ns_id, 0, -1)
		state.buf_rows = height
	else
		-- Batch contiguous dirty rows into single set_lines/clear calls.
		local i = 1
		while i <= #dirty_rows do
			local start_r = dirty_rows[i]
			local chunk = { dirty_lines[i] }
			local j = i + 1
			while j <= #dirty_rows and dirty_rows[j] == dirty_rows[j - 1] + 1 do
				chunk[#chunk + 1] = dirty_lines[j]
				j = j + 1
			end
			local end_r = start_r + #chunk
			vim.api.nvim_buf_clear_namespace(buf, state.ns_id, start_r, end_r)
			vim.api.nvim_buf_set_lines(buf, start_r, end_r, false, chunk)
			i = j
		end
	end

	-- (Re)create extmarks for dirty rows only (all rows on a full redraw).
	local targets = dirty_rows
	if not diff_ok then
		targets = {}
		for row0 = 0, height - 1 do
			targets[#targets + 1] = row0
		end
	end
	for _, row0 in ipairs(targets) do
		local runs = runs_by_row[row0 + 1]
		if runs then
			for k = 1, #runs, 3 do
				vim.api.nvim_buf_set_extmark(buf, state.ns_id, row0, runs[k], {
					end_row = row0,
					end_col = runs[k + 1],
					hl_group = state.hl_names[runs[k + 2]],
				})
			end
		end
	end

	state.prev_plain_lines = lines
	state.prev_plain_runs = runs_by_row
	state.prev_plain_w = width
	state.prev_plain_h = height
end

---Locates the real cursor's screen cell inside the donut float, if any.
---The float paints over the underlying window, so without this the cursor
---block gets overwritten by a donut glyph/blank (its colors vanish, leaving
---at most an underline from the merged attributes). Only block-cursor modes
---are considered (normal/visual/operator-pending); in insert/replace/cmdline
---the native cursor shape differs and is left alone.
---@return integer|nil idx 1-based cell index
---@return integer|nil row0
local function cursor_cell_index(width, height)
	if not state.win or not vim.api.nvim_win_is_valid(state.win) then
		return nil, nil
	end
	local lead = vim.fn.mode(1):sub(1, 1)
	if lead ~= "n" and lead ~= "v" and lead ~= "s" and lead ~= "o" and lead ~= "\22" then
		return nil, nil
	end
	local curwin = vim.api.nvim_get_current_win()
	if curwin == state.win or not vim.api.nvim_win_is_valid(curwin) then
		return nil, nil
	end
	local ok, wcfg = pcall(vim.api.nvim_win_get_config, curwin)
	if not ok or wcfg.relative ~= "" then
		return nil, nil -- cursor lives in a float/popup, not a code window
	end
	local info = vim.fn.getwininfo(state.win)[1]
	if not info then
		return nil, nil
	end
	local cur = vim.api.nvim_win_get_cursor(curwin) -- { lnum (1-based), byte col (0-based) }
	local sp = vim.fn.screenpos(curwin, cur[1], cur[2] + 1)
	if sp.row == 0 or sp.col == 0 then
		return nil, nil
	end
	-- screenpos clamps past-EOL bytes to the end-of-line cell; with
	-- 'virtualedit' the cursor can sit further right -- extend by the
	-- virtual offset so the block lands on the cell actually displayed.
	local curbuf = vim.api.nvim_win_get_buf(curwin)
	local curline = vim.api.nvim_buf_get_lines(curbuf, cur[1] - 1, cur[1], false)[1] or ""
	if cur[2] > #curline then
		sp.col = sp.col + (cur[2] - #curline)
	end
	local row0 = sp.row - info.winrow
	local col0 = sp.col - info.wincol
	if row0 < 0 or row0 >= height or col0 < 0 or col0 >= width then
		return nil, nil
	end
	return row0 * width + col0 + 1, row0
end

---Composites the donut frame with the underlying buffer in background mode.
---Transparent overlap (the only background behavior): cells over code are
---blank, so the native buffer glyph (exact colors, folds) shows through the
---float; the one exception is the cursor cell, drawn with the Cursor
---highlight so the block stays intact over the float.
local function apply_transparent_frame(buf, width, height, output, hl_grid, cfg)
	-- This path now owns the buffer: invalidate the plain-path diff cache.
	state.prev_plain_h = 0
	if state.underlay_dirty or not state.underlay then
		state.underlay = build_underlay_cache(width, height)
		state.underlay_dirty = false
		state.underlay_version = state.underlay_version + 1
		state.row_pure_ver = {}
	end

	local underlay = state.underlay
	---@cast underlay -nil
	local u_chars = underlay.chars
	local u_widths = underlay.widths
	local u_prot = underlay.protected

	local deeznuts_hl_names = state.hl_names
	local u_ver = state.underlay_version
	local row_pure_ver = state.row_pure_ver

	-- The real cursor, if it sits under the float, wins its cell (drawn below
	-- with the Cursor highlight). Moving it dirties only the old/new rows --
	-- no underlay rebuild.
	local cursor_idx, cursor_row = cursor_cell_index(width, height)
	local prev_cursor_row = state.cursor_row
	local cursor_changed = cursor_idx ~= state.cursor_cell

	local dirty_rows = {}
	local dirty_lines = {}
	local extmark_runs = {}

	for row = 0, height - 1 do
		local row_offset = row * width
		local row_has_deeznuts = false
		for dx = 1, width do
			if output[row_offset + dx] ~= " " then
				row_has_deeznuts = true
				break
			end
		end

		local cursor_dirty_row = cursor_changed and (row == cursor_row or row == prev_cursor_row)
		if row_has_deeznuts or row_pure_ver[row] ~= u_ver or cursor_dirty_row then
			local parts = {}
			local byte_pos = 0
			local run_start = nil
			local run_hl = nil
			local dx = 1

			while dx <= width do
				local idx = row_offset + dx
				local deeznuts_ch = output[idx]
				local hl_idx = hl_grid[idx]
				local u_ch = u_chars[idx]

				local cell_str
				local hl_name = nil
				local step_dx = 1

				if idx == cursor_idx then
					-- Cursor wins: redraw the code char (or a blank past EOL)
					-- with the Cursor highlight so the block renders intact
					-- over the float.
					local uw = u_ch and (u_widths[idx] or 1) or 1
					if u_ch and dx + uw - 1 <= width then
						cell_str = u_ch
						step_dx = uw
					else
						cell_str = " "
						step_dx = 1
					end
					hl_name = "Cursor"
				elseif u_ch then
					-- Transparent: blank over every column the underlying
					-- glyph spans, so alignment is preserved and the native
					-- glyph shows through the float untouched.
					local uw = u_widths[idx] or 1
					if dx + uw - 1 > width then
						cell_str = " "
						step_dx = 1
					else
						cell_str = uw == 1 and " " or string.rep(" ", uw)
						step_dx = uw
					end
				elseif u_prot[idx] then
					cell_str = " "
				else
					cell_str = deeznuts_ch
					if deeznuts_ch ~= " " and hl_idx > 0 then
						hl_name = deeznuts_hl_names[hl_idx]
					end
				end

				if hl_name ~= run_hl then
					-- Inlined flush_run(): a fresh closure per row per frame was
					-- pure allocation churn in the hottest compositing loop.
					if run_hl and run_start and byte_pos > run_start then
						extmark_runs[#extmark_runs + 1] = { row, run_start, byte_pos, run_hl }
					end
					run_start = nil
					run_hl = nil
					if hl_name then
						run_start = byte_pos
						run_hl = hl_name
					end
				end

				parts[#parts + 1] = cell_str
				byte_pos = byte_pos + #cell_str
				dx = dx + step_dx
			end

			if run_hl and run_start and byte_pos > run_start then
				extmark_runs[#extmark_runs + 1] = { row, run_start, byte_pos, run_hl }
			end
			dirty_rows[#dirty_rows + 1] = row
			dirty_lines[#dirty_lines + 1] = table.concat(parts)
			row_pure_ver[row] = (not row_has_deeznuts) and u_ver or nil
		end
	end

	state.cursor_cell = cursor_idx
	state.cursor_row = cursor_row

	-- Batch contiguous dirty row updates
	local n_dirty = #dirty_rows
	if n_dirty == 0 then
		return
	end

	-- Tracked locally (only this plugin writes the scratch buffer): equal to
	-- nvim_buf_line_count(buf), without an API round-trip every frame.
	if state.buf_rows ~= height then
		-- First frame or buffer size mismatch: initialize full line count
		local full_lines = {}
		for r = 1, height do
			full_lines[r] = string.rep(" ", width)
		end
		for i = 1, n_dirty do
			full_lines[dirty_rows[i] + 1] = dirty_lines[i]
		end
		vim.api.nvim_buf_set_lines(buf, 0, -1, false, full_lines)
		vim.api.nvim_buf_clear_namespace(buf, state.ns_id, 0, -1)
		state.buf_rows = height
	else
		local i = 1
		while i <= n_dirty do
			local start_r = dirty_rows[i]
			local chunk = { dirty_lines[i] }
			local j = i + 1
			while j <= n_dirty and dirty_rows[j] == dirty_rows[j - 1] + 1 do
				chunk[#chunk + 1] = dirty_lines[j]
				j = j + 1
			end
			local end_r = start_r + #chunk
			vim.api.nvim_buf_clear_namespace(buf, state.ns_id, start_r, end_r)
			vim.api.nvim_buf_set_lines(buf, start_r, end_r, false, chunk)
			i = j
		end
	end

	for _, run in ipairs(extmark_runs) do
		vim.api.nvim_buf_set_extmark(buf, state.ns_id, run[1], run[2], {
			end_row = run[1],
			end_col = run[3],
			hl_group = run[4],
		})
	end
end

local function compute_position(width, height, cfg)
	local bgm = background_mode_options(cfg)
	-- A free position from M.move overrides corner/center in background
	-- mode (clamped to the same bounds corner positioning uses).
	if cfg.mode == "background" and state.position_current then
		local max_row = math.max(0, vim.o.lines - height - 2)
		local max_col = math.max(0, vim.o.columns - width)
		return math.min(math.max(0, state.position_current.row), max_row),
			math.min(math.max(0, state.position_current.col), max_col)
	end
	local corner = bgm.corner or "center"
	if cfg.mode ~= "background" or corner == "center" then
		return math.floor((vim.o.lines - height) / 2), math.floor((vim.o.columns - width) / 2)
	end

	local ox = math.max(0, bgm.offset_x or 0)
	local oy = math.max(0, bgm.offset_y or 0)
	local max_row = math.max(0, vim.o.lines - height - 2)
	local max_col = math.max(0, vim.o.columns - width)

	local row = oy
	local col = ox

	if corner:find("bottom") then
		row = math.max(0, vim.o.lines - height - oy - 2)
	end
	if corner:find("right") then
		col = math.max(0, vim.o.columns - width - ox)
	end

	return math.min(row, max_row), math.min(col, max_col)
end

local function draw_frame_to_buf(width, height, cfg, stride)
	local colorize = has_color_animation(cfg)
	local output, hl_grid = render_frame(width, height, state.A, state.B, state.hue, cfg, colorize, stride)

	if cfg.mode == "background" and bg_adapt_enabled(cfg) then
		apply_transparent_frame(state.buf, width, height, output, hl_grid, cfg)
	else
		apply_palette_extmarks(state.buf, width, height, output, hl_grid)
	end

	return colorize
end

local function redraw_current_frame()
	if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
		return
	end
	local cfg = state.config
	local width = math.min(size_options(cfg).width, vim.o.columns - 4)
	local height = math.min(size_options(cfg).height, vim.o.lines - 4)
	draw_frame_to_buf(width, height, cfg)
end

-- vim.cmd is a callable table, not a function, so pcall needs a wrapper
-- (defined once to avoid a per-frame closure allocation).
local redraw_cmd = function()
	vim.cmd("redraw")
end

local function safe_redraw()
	pcall(redraw_cmd)
end

---Repaints the UI now (mirrors the flush guard in step_once). Needed when
---only highlight *definitions* changed (glyph fade toggle): extmark group
---names stay the same, so without this a paused donut would not repaint.
local function repaint_now()
	local mode_lead = vim.fn.mode(1):sub(1, 1)
	if mode_lead ~= "r" and mode_lead ~= "!" and vim.fn.getcmdwintype() == "" and vim.fn.pumvisible() == 0 then
		safe_redraw()
	end
end

---Advances rotation/hue by a wall-clock duration, expressed in nominal
---frames (1000/fps ms each). At a steady frame rate scale == 1 and this is
---exactly the old per-frame increment; when a frame lands late or early the
---donut keeps its true angular velocity instead of speeding up/slowing down
---with timer jitter. The step is clamped to 3 nominal frames so a long block
---(e.g. Neovim sitting in vgetorpeek on a pending keymap) resumes smoothly
---instead of teleporting to where it "should" have been.
local function integrate_angles(cfg, ms, colorize)
	if not ms or ms <= 0 then
		return
	end
	local nominal_ms = 1000 / math.max(1, cfg.fps)
	local scale = math.min(ms, 3 * nominal_ms) / nominal_ms
	if colorize then
		state.hue = (state.hue + (colors_options(cfg).palette_speed or defaults.colors.palette_speed) * scale) % 360
	end
	state.A = state.A + cfg.speed_a * scale
	state.B = state.B + cfg.speed_b * scale
end

---@param advance_before_ms number|nil integrate before drawing (timer path)
---@param advance_after_ms number|nil integrate after drawing (manual step:
---        preserves the historical "draw, then advance one frame" semantics)
---@param stride integer|nil sample stride (1 = full quality; manual steps
---        and redraws always use full quality)
local function step_once(width, height, cfg, advance_before_ms, advance_after_ms, stride)
	if
		not state.buf
		or not vim.api.nvim_buf_is_valid(state.buf)
		or not state.win
		or not vim.api.nvim_win_is_valid(state.win)
	then
		M.stop()
		return
	end

	local colorize_pre = has_color_animation(cfg)
	integrate_angles(cfg, advance_before_ms, colorize_pre)

	state.frame_tick = state.frame_tick + 1
	-- Live background tracking for the glyph fade: the blend is baked into
	-- DeeznutsPalette* definitions, so poll the resolved background ~1/sec and
	-- rebake the palette when it changes (covers direct nvim_set_hl bg
	-- changes too, not just :colorscheme, which also rebuilds via autocmd).
	if effective_fade_level(cfg) > 0 and (state.frame_tick % math.max(1, floor(cfg.fps)) == 0) then
		local bg_now = resolve_background_rgb(cfg)
		local used = state.fade_bg_used
		if not used or bg_now[1] ~= used[1] or bg_now[2] ~= used[2] or bg_now[3] ~= used[3] then
			if has_color_animation(cfg) then
				state.hl_names = ensure_palette_highlights(cfg)
			else
				state.fade_bg_used = { bg_now[1], bg_now[2], bg_now[3] }
			end
		end
	end
	local refresh_every = math.max(1, floor(cfg.fps / 2))
	if
		cfg.mode == "background"
		and bg_adapt_enabled(cfg)
		and not state.underlay_dirty
		and (state.frame_tick % refresh_every == 0)
	then
		if compute_viewport_sig() ~= state.underlay_sig then
			state.underlay_dirty = true
		end
	end

	local colorize = draw_frame_to_buf(width, height, cfg, stride)
	integrate_angles(cfg, advance_after_ms, colorize)

	-- Flush frames across normal, pending-keymap, operator-pending, visual, insert, and command-line modes
	local mode_lead = vim.fn.mode(1):sub(1, 1)
	if mode_lead ~= "r" and mode_lead ~= "!" and vim.fn.getcmdwintype() == "" and vim.fn.pumvisible() == 0 then
		safe_redraw()
	end
end

---Applies a palette spec on the fly without restarting the animation.
---@param spec table { name?: string, hex?: string[]|vim.NIL, hl_groups?: string[]|vim.NIL }
function M.set_palette(spec)
	spec = spec or {}
	local cfg = state.config
	local copts = ensure_colors_options(cfg)

	if spec.hex == vim.NIL then
		copts.hex = nil
	elseif spec.hex ~= nil then
		copts.hex = spec.hex
	end

	if spec.hl_groups == vim.NIL then
		copts.hl_groups = nil
	elseif spec.hl_groups ~= nil then
		copts.hl_groups = spec.hl_groups
	end

	-- Active mode follows precedence (hl_groups first) for the resulting
	-- lists; with neither set the previous mode is kept (monochrome).
	if type(copts.hl_groups) == "table" and #copts.hl_groups > 0 then
		state.palette_mode = "hl_groups"
	elseif type(copts.hex) == "table" and #copts.hex > 0 then
		state.palette_mode = "hex"
	end

	if has_color_animation(cfg) then
		state.hl_names = ensure_palette_highlights(cfg)
	end

	redraw_current_frame()
	if spec.name then
		notify("deeznuts.nvim palette: " .. spec.name, vim.log.levels.INFO)
	end
end

-- Effective palette specs: the configured presets, or a built-in
-- default spec when none are provided (so index 1 always exists).
-- palette_presets may also be a function returning the spec list (or a
-- single spec); it is re-evaluated on every use so it can follow dynamic
-- state, e.g. the current colorscheme.
local function palette_specs(copts)
	local presets = copts.palette_presets
	if type(presets) == "function" then
		local ok, result = pcall(presets)
		if ok then
			presets = result
		else
			notify("deeznuts.nvim palette_presets function failed: " .. tostring(result), vim.log.levels.ERROR)
			presets = nil
		end
	end
	if type(presets) == "table" then
		-- A single spec table (fields but no list) is wrapped as a list.
		if presets[1] == nil and (presets.hl_groups ~= nil or presets.hex ~= nil) then
			presets = { presets }
		end
		if #presets > 0 then
			return presets
		end
	end
	return {
		{
			name = "Default",
			hl_groups = { "Function", "Keyword", "Type" },
			hex = { "#ff595e", "#ffca3a", "#1982c4" },
		},
	}
end

-- Applies a spec's lists whole to config (missing list = cleared) and
-- derives the active mode by precedence, without notifying. Used to
-- activate the first spec on setup() and on explicit start() presets.
local function apply_palette_spec(copts, spec)
	copts.hl_groups = type(spec.hl_groups) == "table" and spec.hl_groups or nil
	copts.hex = type(spec.hex) == "table" and spec.hex or nil
	if type(copts.hl_groups) == "table" and #copts.hl_groups > 0 then
		state.palette_mode = "hl_groups"
	elseif type(copts.hex) == "table" and #copts.hex > 0 then
		state.palette_mode = "hex"
	end
end

---Toggles the active mode within the current palette spec between
---colorscheme hl_groups and custom hex. When the other mode's list is
---unset in the current spec (or neither is set), warns and returns false.
---@return boolean flipped
function M.toggle_palette()
	local cfg = state.config
	local copts = ensure_colors_options(cfg)
	local other = state.palette_mode == "hex" and "hl_groups" or "hex"
	local list = copts[other] --[[@as string[]|nil]]
	if type(list) ~= "table" or #list == 0 then
		local current = (state.palette_mode == "hex" and copts.hex or copts.hl_groups) --[[@as string[]|nil]]
		if type(current) ~= "table" or #current == 0 then
			notify(
				"deeznuts.nvim toggle colorscheme: no hl_groups/hex palette in current palette (add them to a colors.palette_presets entry)",
				vim.log.levels.WARN
			)
		else
			notify(
				"deeznuts.nvim toggle colorscheme: no "
					.. other
					.. " palette in current palette (add "
					.. other
					.. " to this colors.palette_presets entry or use :DeeznutsCycle palette)",
				vim.log.levels.WARN
			)
		end
		return false
	end
	state.palette_mode = other
	if has_color_animation(cfg) then
		state.hl_names = ensure_palette_highlights(cfg)
	end
	redraw_current_frame()
	notify(
		"deeznuts.nvim palette: " .. (other == "hex" and "Custom Hex" or "Colorscheme Highlights"),
		vim.log.levels.INFO
	)
	return true
end

---Cycles palette specs: colors.palette_presets in order (the first
---entry is the default palette; a built-in default spec is used when
---none are configured). Applying a spec resets its active mode by
---precedence (hl_groups first, then hex); use toggle_palette() to
---flip within the spec.
---@param dir integer|nil 1 = next spec (default), -1 = previous spec
function M.cycle_palette(dir)
	dir = dir == -1 and -1 or 1
	local cfg = state.config
	local copts = colors_options(cfg)
	local specs = palette_specs(copts)

	if state.palette_spec_idx == 0 then
		-- First cycle after setup(): the current palette is effectively
		-- the first spec (index 1), so step from there.
		state.palette_spec_idx = dir > 0 and math.min(2, #specs) or #specs
	else
		state.palette_spec_idx = ((state.palette_spec_idx - 1 + dir) % #specs) + 1
	end

	local spec = specs[state.palette_spec_idx]
	M.set_palette({
		name = spec.name,
		hl_groups = spec.hl_groups or vim.NIL,
		hex = spec.hex or vim.NIL,
	})
end

local function sync_win_title()
	if not state.win or not vim.api.nvim_win_is_valid(state.win) then
		return
	end
	if not has_border(state.config) then
		return
	end
	local fopts = float_mode_options(state.config)
	local title = state.paused and fopts.paused_title or fopts.title
	if title and title ~= "" then
		pcall(vim.api.nvim_win_set_config, state.win, {
			title = title,
			title_pos = "center",
		})
	end
end

function M.pause()
	if not state.paused then
		state.paused = true
		sync_win_title()
	end
end

function M.resume()
	if state.paused then
		state.paused = false
		sync_win_title()
	end
end

function M.toggle_pause()
	if state.paused then
		M.resume()
	else
		M.pause()
	end
end

---Steps the animation by a signed number of frames while paused. This is
---a pure frame step: positive steps forward, negative steps back (0 just
---redraws the current frame), and it never moves the window -- use
---set_corner()/cycle_corner() (or :Deeznuts position /
---:DeeznutsCycle position) to reposition the window. Like the historical
---one-frame step, the current frame is drawn first and the angle/hue
---advance lands after it, at full quality.
---@param frames integer|nil frame count (default 1; negative = backwards)
---@return boolean success
function M.step(frames)
	if not state.paused then
		return false
	end
	if
		frames ~= nil
		and (
			type(frames) ~= "number"
			or frames ~= frames
			or frames == math.huge
			or frames == -math.huge
			or frames % 1 ~= 0
		)
	then
		notify("deeznuts.nvim step expects an integer frame count", vim.log.levels.ERROR)
		return false
	end
	if not state.win or not vim.api.nvim_win_is_valid(state.win) then
		return false
	end
	local cfg = state.config
	local width = math.min(size_options(cfg).width, vim.o.columns - 4)
	local height = math.min(size_options(cfg).height, vim.o.lines - 4)
	step_once(width, height, cfg, nil, nil, 1)
	local n = frames or 1
	if n ~= 0 then
		if has_color_animation(cfg) then
			state.hue = (state.hue + (colors_options(cfg).palette_speed or defaults.colors.palette_speed) * n) % 360
		end
		state.A = state.A + cfg.speed_a * n
		state.B = state.B + cfg.speed_b * n
	end
	return true
end

function M.stop()
	vim.api.nvim_clear_autocmds({ group = state.aug_id })

	if state.timer then
		state.timer:stop()
		if not state.timer:is_closing() then
			state.timer:close()
		end
		state.timer = nil
	end

	if state.win and vim.api.nvim_win_is_valid(state.win) then
		vim.api.nvim_win_close(state.win, true)
	end
	state.win = nil

	if state.buf and vim.api.nvim_buf_is_valid(state.buf) then
		vim.api.nvim_buf_delete(state.buf, { force = true })
	end
	state.buf = nil
	state.paused = false
	state.underlay = nil
	state.underlay_dirty = true
	state.underlay_sig = ""
	state.row_pure_ver = {}
	state.buf_rows = 0
	state.prev_plain_lines = {}
	state.prev_plain_runs = {}
	state.prev_plain_w = 0
	state.prev_plain_h = 0
	state.sample_stride = 1
	state.frame_ema_ms = nil
	state.adapt_bad = 0
	state.adapt_good = 0
	state.adapt_cooldown = 0
	state.next_deadline = nil
	state.last_fire_at = nil
	state.cursor_cell = nil
	state.cursor_row = nil
end

---Enables or disables syntax adaptation in background mode on the fly.
---Adaptation is transparent passthrough: with it on, donut cells over code
---are blank so the native glyph shows through; with it off, the plain donut
---draws over everything.
---@param enabled boolean
function M.set_adapt_syntax(enabled)
	if type(state.config.background_mode) ~= "table" then
		state.config.background_mode = {}
	end
	state.config.background_mode.adapt_syntax = enabled and true or false
	state.row_pure_ver = {}
	state.prev_plain_h = 0 -- force a full redraw on the next plain frame
	if bg_adapt_enabled(state.config) then
		state.underlay_dirty = true
	else
		state.underlay = nil
		state.underlay_sig = ""
	end
	redraw_current_frame()
	notify(
		"deeznuts.nvim syntax adaptation: " .. (bg_adapt_enabled(state.config) and "ON" or "OFF"),
		vim.log.levels.INFO
	)
end

---Toggles syntax adaptation in background mode on the fly.
function M.toggle_adapt_syntax()
	M.set_adapt_syntax(not bg_adapt_enabled(state.config))
end

---Moves the background-mode overlay by whole screen cells. Background mode
---only: in float mode this is rejected with a notification. The first move
---pins a free (row, col) position that overrides background_mode.corner; the named
---corner commands (set_corner/cycle_corner) clear it again. With
---background_mode.wrap = false the move clamps at the screen edge (partial moves
---land on the edge) and warns; with wrap = true the overflow wraps around
---to the opposite edge. Bounds match corner positioning (the bottom 2
---rows -- statusline/cmdline -- stay clear).
---@param direction string "up"|"down"|"left"|"right"
---@param cells integer|nil cells to move (default 1; must be >= 1)
---@return boolean success (false when rejected, invalid, not running, or already at the edge with wrap off)
function M.move(direction, cells)
	local cfg = state.config
	if cfg.mode ~= "background" then
		notify(
			"deeznuts.nvim move is only available in background mode (current mode: " .. tostring(cfg.mode) .. ")",
			vim.log.levels.ERROR
		)
		return false
	end
	local valid_dir = false
	for _, d in ipairs(move_directions) do
		if d == direction then
			valid_dir = true
			break
		end
	end
	if not valid_dir then
		notify(
			"deeznuts.nvim usage: move expects up|down|left|right (got '" .. tostring(direction) .. "')",
			vim.log.levels.ERROR
		)
		return false
	end
	if
		cells ~= nil
		and (type(cells) ~= "number" or cells ~= cells or cells == math.huge or cells % 1 ~= 0 or cells < 1)
	then
		notify("deeznuts.nvim move cells must be a positive integer", vim.log.levels.ERROR)
		return false
	end
	if not state.win or not vim.api.nvim_win_is_valid(state.win) then
		notify("deeznuts.nvim move: donut is not running", vim.log.levels.ERROR)
		return false
	end
	local bgm = background_mode_options(cfg)
	local n = cells or 1

	local w = vim.api.nvim_win_get_width(state.win)
	local h = vim.api.nvim_win_get_height(state.win)
	local info = vim.fn.getwininfo(state.win)[1]
	if not info then
		return false
	end
	local cur_row, cur_col = info.winrow - 1, info.wincol - 1
	local max_row = math.max(0, vim.o.lines - h - 2)
	local max_col = math.max(0, vim.o.columns - w)

	local target_row, target_col = cur_row, cur_col
	if direction == "up" then
		target_row = cur_row - n
	elseif direction == "down" then
		target_row = cur_row + n
	elseif direction == "left" then
		target_col = cur_col - n
	else
		target_col = cur_col + n
	end

	local new_row, new_col = target_row, target_col
	if bgm.wrap == true then
		-- Lua's % is floored, so negative targets wrap to the far edge too.
		new_row = target_row % (max_row + 1)
		new_col = target_col % (max_col + 1)
	else
		new_row = math.min(math.max(target_row, 0), max_row)
		new_col = math.min(math.max(target_col, 0), max_col)
		if new_row ~= target_row or new_col ~= target_col then
			local edge = target_row < 0 and "top"
				or target_row > max_row and "bottom"
				or target_col < 0 and "left"
				or "right"
			notify_debounced("move", "deeznuts.nvim move reached the " .. edge .. " edge", vim.log.levels.WARN)
		end
	end

	state.position_current = { row = new_row, col = new_col }
	if new_row == cur_row and new_col == cur_col then
		return false -- already at the edge (wrap off; warned above if applicable)
	end
	pcall(vim.api.nvim_win_set_config, state.win, {
		relative = "editor",
		width = w,
		height = h,
		row = new_row,
		col = new_col,
	})
	-- The underlay mapping depends on the float's screen rect.
	state.underlay_dirty = true
	state.row_pure_ver = {}
	state.cursor_cell = nil
	state.cursor_row = nil
	redraw_current_frame()
	return true
end

-- Clockwise cycle order (center last; cycling from center wraps to top_right).
local corners = { "top_right", "bottom_right", "bottom_left", "top_left", "center" }

---Sets the donut window position on the fly (repositions the live window).
---@param corner string center|top_right|bottom_right|bottom_left|top_left
---@return boolean success
function M.set_corner(corner)
	local valid = false
	for _, c in ipairs(corners) do
		if c == corner then
			valid = true
			break
		end
	end
	if not valid then
		notify("deeznuts.nvim position must be one of: " .. table.concat(corners, " "), vim.log.levels.ERROR)
		return false
	end
	if type(state.config.background_mode) ~= "table" then
		state.config.background_mode = {}
	end
	state.config.background_mode.corner = corner
	state.position_current = nil -- named corners win back over a free move position
	if state.win and vim.api.nvim_win_is_valid(state.win) then
		local w = vim.api.nvim_win_get_width(state.win)
		local h = vim.api.nvim_win_get_height(state.win)
		local row, col = compute_position(w, h, state.config)
		pcall(vim.api.nvim_win_set_config, state.win, {
			relative = "editor",
			width = w,
			height = h,
			row = row,
			col = col,
		})
		-- The underlay mapping depends on the float's screen rect.
		state.underlay_dirty = true
		state.row_pure_ver = {}
		state.cursor_cell = nil
		state.cursor_row = nil
		redraw_current_frame()
	end
	notify_debounced("position", "deeznuts.nvim position: " .. corner, vim.log.levels.INFO)
	return true
end

---Cycles the donut window position through the corners.
---@param direction string|nil "clockwise" (default) or "counter_clockwise"
---@return boolean success
function M.cycle_corner(direction)
	direction = direction or "clockwise"
	if direction ~= "clockwise" and direction ~= "counter_clockwise" then
		notify(
			"deeznuts.nvim cycle direction must be clockwise or counter_clockwise (got '" .. tostring(direction) .. "')",
			vim.log.levels.ERROR
		)
		return false
	end
	local cur = background_mode_options(state.config).corner or "center"
	local idx = 1
	for i, c in ipairs(corners) do
		if c == cur then
			idx = i
			break
		end
	end
	if direction == "clockwise" then
		return M.set_corner(corners[(idx % #corners) + 1])
	end
	-- Lua's % is floored, so idx=1 wraps to the last corner (center).
	return M.set_corner(corners[((idx - 2) % #corners) + 1])
end

local function rebuild_palette_and_redraw(notify_msg)
	local cfg = state.config
	if has_color_animation(cfg) then
		state.hl_names = ensure_palette_highlights(cfg)
	end
	state.prev_plain_h = 0 -- force plain path to rewrite (paused-safe)
	redraw_current_frame()
	repaint_now()
	if notify_msg then
		notify(notify_msg, vim.log.levels.INFO)
	end
end

---Sets the visible-glyph fade level (0 = opaque, 1 = fully blended into
---the background) and applies it immediately by rebuilding the palette.
---A level of 0 turns the fade off (the level is remembered for toggling).
---@param level number 0..1 (clamped)
function M.set_fade_level(level)
	local cfg = state.config
	local raw = tonumber(level) or 0
	local lvl = clamp01(raw)
	-- Reaching a 0%/100% threshold by clamping: warn (instead of the info
	-- line below) so stepping past a bound never looks like a no-op.
	local bound_hit = raw < 0 and "minimum (0%)" or (raw > 1 and "maximum (100%)" or nil)
	if lvl > 0 then
		state.fade_enabled = true
	else
		state.fade_enabled = false
	end
	ensure_fade_level_options(cfg).initial = lvl
	if not has_color_animation(cfg) then
		notify("deeznuts.nvim fade level needs a color palette (colors.hex/colors.hl_groups)", vim.log.levels.WARN)
		return
	end
	if bound_hit then
		rebuild_palette_and_redraw(nil)
		notify("deeznuts.nvim fade level reached " .. bound_hit, vim.log.levels.WARN)
		return
	end
	local msg = lvl > 0 and ("deeznuts.nvim fade level: " .. floor(lvl * 100 + 0.5) .. "%")
		or "deeznuts.nvim fade level: OFF"
	rebuild_palette_and_redraw(msg)
end

---Toggles the visible-glyph fade on the fly. Turning on uses
---colors.fade_level.initial if set (> 0), otherwise colors.fade_level.toggled.
function M.toggle_fade_level()
	local cfg = state.config
	if not has_color_animation(cfg) then
		notify("deeznuts.nvim fade level needs a color palette (colors.hex/colors.hl_groups)", vim.log.levels.WARN)
		return
	end
	if effective_fade_level(cfg) > 0 then
		state.fade_enabled = false
		rebuild_palette_and_redraw("deeznuts.nvim fade level: OFF")
	else
		state.fade_enabled = true
		local lvl = effective_fade_level(cfg)
		rebuild_palette_and_redraw("deeznuts.nvim fade level: " .. floor(lvl * 100 + 0.5) .. "%")
	end
end

---Steps the visible-glyph fade by `delta` from the current effective level
---and applies it immediately. The result is clamped to 0..1 (stepping past
---a bound warns via set_fade_level). Stepping up from opaque turns the fade
---on; stepping down to 0 turns it off.
---@param delta number e.g. 0.1 / -0.1
function M.adjust_fade_level(delta)
	local cfg = state.config
	if not has_color_animation(cfg) then
		notify("deeznuts.nvim fade level needs a color palette (colors.hex/colors.hl_groups)", vim.log.levels.WARN)
		return
	end
	-- Pass the raw sum: set_fade_level clamps and warns at the 0%/100% bounds.
	M.set_fade_level(effective_fade_level(cfg) + (tonumber(delta) or 0))
end

-- Size bounds: minimums are config (seen-able floor); maximums default to the
-- current allowed screen max (columns-4 / lines-4, the same clamp window
-- creation applies) and can be capped lower via config.
local function clamp_size_value(v, lo, hi)
	return math.max(lo, math.min(hi, math.floor((tonumber(v) or lo) + 0.5)))
end

local function size_bounds(cfg)
	local min_w = math.max(1, math.floor(tonumber(size_options(cfg).min_width) or 1))
	local min_h = math.max(1, math.floor(tonumber(size_options(cfg).min_height) or 1))
	local max_w = size_options(cfg).max_width ~= nil and math.floor(tonumber(size_options(cfg).max_width) or 0)
		or (vim.o.columns - 4)
	local max_h = size_options(cfg).max_height ~= nil and math.floor(tonumber(size_options(cfg).max_height) or 0)
		or (vim.o.lines - 4)
	max_w = math.max(min_w, math.min(max_w, math.max(1, vim.o.columns - 4)))
	max_h = math.max(min_h, math.min(max_h, math.max(1, vim.o.lines - 4)))
	return min_w, min_h, max_w, max_h
end

local function clamped_size(w, h, cfg)
	local min_w, min_h, max_w, max_h = size_bounds(cfg)
	return {
		width = clamp_size_value(w, min_w, max_w),
		height = clamp_size_value(h, min_h, max_h),
	}
end

-- Which bounds a requested size actually clamped against (empty if none).
-- A bound only counts when the clamped value sits on it, so ordinary
-- rounding of fractional sizes never warns.
local function clamp_hits(req_w, req_h, clamped, cfg)
	local min_w, min_h, max_w, max_h = size_bounds(cfg)
	local hits = {}
	local function check(req, got, dim, lo, hi)
		if got == lo and req < lo then
			hits[#hits + 1] = dim .. " minimum (" .. lo .. ")"
		elseif got == hi and req > hi then
			hits[#hits + 1] = dim .. " maximum (" .. hi .. ")"
		end
	end
	check(req_w, clamped.width, "width", min_w, max_w)
	check(req_h, clamped.height, "height", min_h, max_h)
	return hits
end

-- Adopts a size as the current size (clamped), persists it into config, and
-- restarts the window when running so the new size takes effect immediately.
local function apply_current_size(w, h)
	local clamped = clamped_size(w, h, state.config)
	local hits = clamp_hits(w, h, clamped, state.config)
	state.size_current = clamped
	ensure_size_options(state.config).width = clamped.width
	ensure_size_options(state.config).height = clamped.height
	if state.win and vim.api.nvim_win_is_valid(state.win) then
		M.start()
	end
	if #hits > 0 then
		-- Reaching a min/max threshold: warn (named bounds) instead of the
		-- plain size info, so a clamped resize never looks like a no-op.
		notify_debounced(
			"resize",
			"deeznuts.nvim resize reached "
				.. table.concat(hits, ", ")
				.. " - size: "
				.. clamped.width
				.. "x"
				.. clamped.height,
			vim.log.levels.WARN
		)
	else
		notify_debounced(
			"resize",
			"deeznuts.nvim size: " .. clamped.width .. "x" .. clamped.height,
			vim.log.levels.INFO
		)
	end
	return true
end

function M.start(opts)
	M.stop()
	opts = normalize_size_sugar(opts)

	local cfg = vim.tbl_deep_extend("force", state.config, opts or {})
	ensure_size_options(cfg)
	ensure_colors_options(cfg)
	state.config = cfg

	-- Explicit palette_presets in start() opts activate the first spec
	-- (and reset the cycle position to it); otherwise the current spec
	-- and mode persist across hide/show like the palette itself.
	if opts and type(opts.colors) == "table" and opts.colors.palette_presets ~= nil then
		state.palette_spec_idx = 0
		apply_palette_spec(cfg.colors, palette_specs(cfg.colors)[1])
	end

	-- An explicit bg corner in start() opts (e.g. the :Deeznuts background_mode
	-- preset) wins back over a free move position.
	if opts and type(opts.background_mode) == "table" and opts.background_mode.corner ~= nil then
		state.position_current = nil
	end

	-- An explicit colors.fade_level.initial in start() opts resets the
	-- toggle state to match (> 0 = on at that level, 0 = off), overriding
	-- a prior toggle.
	if
		opts
		and type(opts.colors) == "table"
		and type(opts.colors.fade_level) == "table"
		and opts.colors.fade_level.initial ~= nil
	then
		state.fade_enabled = clamp01(opts.colors.fade_level.initial) > 0
	end

	-- Size adoption: explicit size.width/height opts (or flat width/height
	-- sugar, normalized above) become the new preference (and current);
	-- missing dimensions adopt the current size, so a plain
	-- start()/toggle-show reuses the size from smaller/bigger/factor resizes
	-- instead of snapping back to the preference. Colors/corner/blend/fade
	-- likewise persist via state.config across hide/show.
	local o_size = opts and type(opts.size) == "table" and opts.size or nil
	if o_size and o_size.width ~= nil then
		state.size_preference.width = o_size.width
	end
	if o_size and o_size.height ~= nil then
		state.size_preference.height = o_size.height
	end
	local adopted = clamped_size(
		(o_size and o_size.width ~= nil) and state.size_preference.width or state.size_current.width,
		(o_size and o_size.height ~= nil) and state.size_preference.height or state.size_current.height,
		cfg
	)
	ensure_size_options(cfg).width, ensure_size_options(cfg).height = adopted.width, adopted.height
	state.config = cfg
	state.size_current = adopted

	if has_color_animation(cfg) then
		state.hl_names = ensure_palette_highlights(cfg)
	end

	local is_bg = (cfg.mode == "background")
	-- Background mode is always non-focusable; float mode follows
	-- float_mode.focusable (default true).
	local fopts = float_mode_options(cfg)
	local focusable = (not is_bg) and fopts.focusable ~= false
	local width = math.min(size_options(cfg).width, vim.o.columns - 4)
	local height = math.min(size_options(cfg).height, vim.o.lines - 4)

	state.buf = vim.api.nvim_create_buf(false, true)
	vim.bo[state.buf].bufhidden = "wipe"
	vim.bo[state.buf].filetype = "deeznuts_window"

	local row, col = compute_position(width, height, cfg)

	local win_opts = {
		relative = "editor",
		width = width,
		height = height,
		row = row,
		col = col,
		focusable = focusable,
		style = "minimal",
		border = is_bg and "none" or fopts.border,
		zindex = cfg.zindex or (is_bg and 5 or 50),
	}

	if has_border(cfg) and fopts.title and fopts.title ~= "" then
		win_opts.title = fopts.title
		win_opts.title_pos = "center"
	end

	state.win = vim.api.nvim_open_win(state.buf, focusable, win_opts)

	vim.wo[state.win].winhl = "Normal:" .. cfg.window_hl_group
	local bgm = background_mode_options(cfg)
	if is_bg and bgm.winblend then
		vim.wo[state.win].winblend = math.max(0, math.min(100, bgm.winblend))
	end

	-- Syntax adaptation is transparent passthrough: donut cells over code
	-- are blank and rely on the float being see-through; below winblend=100
	-- the code underneath is dimmed (at 0 it would be hidden behind those
	-- blanks). Warn once per start, don't force the user's setting.
	if is_bg and bg_adapt_enabled(cfg) and (bgm.winblend or 0) < 100 then
		notify(
			"deeznuts.nvim: background syntax adaptation works best with winblend=100 (currently "
				.. tostring(bgm.winblend)
				.. "); underlying code will be dimmed/hidden where the donut overlaps",
			vim.log.levels.WARN
		)
	end

	if focusable then
		local map_opts = { buffer = state.buf, silent = true, nowait = true }
		vim.keymap.set("n", "q", M.stop, map_opts)
		vim.keymap.set("n", "<Esc>", M.stop, map_opts)
		vim.keymap.set("n", "<Space>", M.toggle_pause, map_opts)
		vim.keymap.set("n", "p", M.toggle_pause, map_opts)
		vim.keymap.set("n", ".", M.step, map_opts)
		vim.keymap.set("n", "c", M.cycle_palette, map_opts)
		vim.keymap.set("n", "s", M.toggle_adapt_syntax, map_opts)
	end

	vim.api.nvim_create_autocmd("ColorScheme", {
		group = state.aug_id,
		callback = function()
			state.underlay_dirty = true
			state.row_pure_ver = {}
			if has_color_animation(state.config) then
				state.hl_names = ensure_palette_highlights(state.config)
				redraw_current_frame()
			end
		end,
	})

	if is_bg then
		state.underlay_dirty = true
		vim.api.nvim_create_autocmd({
			"TextChanged",
			"TextChangedI",
			"TextChangedP",
			"WinScrolled",
			"WinResized",
			"VimResized",
			"WinEnter",
			"BufEnter",
			"BufWinEnter",
			"TabEnter",
			"OptionSet",
			"DiagnosticChanged",
			"LspAttach",
		}, {
			group = state.aug_id,
			callback = function(ev)
				if not bg_adapt_enabled(state.config) or ev.buf == state.buf then
					return
				end
				state.underlay_dirty = true
			end,
		})
	end

	vim.api.nvim_create_autocmd("WinClosed", {
		group = state.aug_id,
		pattern = tostring(state.win),
		once = true,
		callback = M.stop,
	})

	-- Deadline scheduler (replaces the fixed-repeat libuv timer):
	--  * Frames are aimed at absolute deadlines (start + k*interval), so a
	--    late frame shortens the *next* wait instead of shifting every later
	--    frame -- no accumulating drift, no jitter build-up.
	--  * Deadlines missed while Neovim was busy (typing burst, underlay
	--    rebuild, a pending keymap prefix blocking vim.schedule) are dropped
	--    wholesale: we never burst-render a backlog of stale frames.
	--  * Motion is integrated from real elapsed time (see integrate_angles),
	--    clamped to 3 nominal frames, so the spin neither slows during a
	--    stall nor teleports afterwards.
	--  * Frame durations feed an EMA; if frames keep eating most of the
	--    budget, the sample stride rises (dynamic resolution: 1 -> 2 -> 3)
	--    and falls back with hysteresis once there is headroom again.
	local interval = math.max(1, math.floor(1000 / math.max(1, cfg.fps)))
	local timer = uv.new_timer()
	if not timer then
		notify("deeznuts.nvim: failed to create animation timer", vim.log.levels.ERROR)
		return
	end
	state.timer = timer
	state.sample_stride = 1
	state.frame_ema_ms = nil
	state.adapt_bad = 0
	state.adapt_good = 0
	state.adapt_cooldown = 0
	state.next_deadline = uv.now()
	state.last_fire_at = state.next_deadline

	local schedule_next
	schedule_next = function()
		if state.timer ~= timer or state.next_deadline == nil then
			return -- stopped/superseded while we were running
		end
		local delay = state.next_deadline - uv.now()
		if delay < 0 then
			delay = 0
		end
		timer:start(
			delay,
			0,
			vim.schedule_wrap(function()
				-- stop() may have run while this callback sat in the schedule
				-- queue (it nils next_deadline and closes the timer); a queued
				-- tick from a dead run must not touch the deadline arithmetic.
				if state.timer ~= timer or state.next_deadline == nil then
					return
				end
				local fired_at = uv.now()
				state.next_deadline = state.next_deadline + interval

				if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
					M.stop()
					return
				end

				if state.paused then
					-- Keep the phase (and last_fire_at) fresh so resume continues
					-- with a single nominal step instead of a clamped jump, and
					-- drop deadlines missed while paused instead of spinning
					-- through them one no-op tick at a time.
					state.last_fire_at = fired_at
					local now_paused = uv.now()
					while state.next_deadline <= now_paused do
						state.next_deadline = state.next_deadline + interval
					end
					schedule_next()
					return
				end

				local dt_ms = fired_at - (state.last_fire_at or fired_at)
				state.last_fire_at = fired_at

				local h0 = uv.hrtime()
				step_once(width, height, cfg, dt_ms, nil, state.sample_stride or 1)
				if state.timer ~= timer then
					return -- step_once stopped us (window/buffer went away)
				end
				local frame_ms = (uv.hrtime() - h0) / 1e6

				if cfg.dynamic_sampling then
					local ema = state.frame_ema_ms
					state.frame_ema_ms = ema and (ema * 0.8 + frame_ms * 0.2) or frame_ms
					if state.adapt_cooldown > 0 then
						state.adapt_cooldown = state.adapt_cooldown - 1
					end
					if state.frame_ema_ms > interval * 0.85 then
						state.adapt_bad = state.adapt_bad + 1
						state.adapt_good = 0
					elseif state.frame_ema_ms < interval * 0.35 then
						state.adapt_good = state.adapt_good + 1
						state.adapt_bad = 0
					else
						state.adapt_bad = 0
						state.adapt_good = 0
					end
					if state.adapt_bad >= 6 and state.adapt_cooldown <= 0 and (state.sample_stride or 1) < 3 then
						state.sample_stride = (state.sample_stride or 1) + 1
						state.adapt_bad = 0
						state.adapt_cooldown = 45
					elseif state.adapt_good >= 50 and state.adapt_cooldown <= 0 and (state.sample_stride or 1) > 1 then
						state.sample_stride = state.sample_stride - 1
						state.adapt_good = 0
						state.adapt_cooldown = 45
					end
				end

				-- Drop every deadline already in the past; aim at the next future
				-- phase tick. This is what prevents catch-up bursts after a stall.
				local now_after = uv.now()
				while state.next_deadline <= now_after do
					state.next_deadline = state.next_deadline + interval
				end
				schedule_next()
			end)
		)
	end
	schedule_next()
end

function M.toggle(opts)
	if state.win and vim.api.nvim_win_is_valid(state.win) then
		M.stop()
	else
		M.start(opts)
	end
end

---Resizes the donut window.
---Three forms:
--- * resize({ size = { width?, height? }, ...opts }) — merge config opts
---   (explicit size.width/height, or flat width/height sugar, become the
---   new preference size) and restart if running.
--- * resize(factor) — `:Deeznuts resize <float>`: scale the current size by
---   a positive numeric factor, clamped to the resize min/max bounds.
--- * resize("smaller"|"bigger"|"default") — step the current size by the
---   configured fixed steps, or reset the current size to the preference.
---The current size persists across stop/start (toggle-show adopts it).
---@param opts table|number|string
---@return boolean success
function M.resize(opts)
	if type(opts) == "number" then
		local factor = opts
		if factor <= 0 or factor ~= factor or factor == math.huge then
			notify("deeznuts.nvim resize factor must be a positive number", vim.log.levels.ERROR)
			return false
		end
		return apply_current_size(state.size_current.width * factor, state.size_current.height * factor)
	end
	if type(opts) == "string" then
		if opts == "smaller" or opts == "bigger" then
			local cfg = state.config
			local sign = opts == "bigger" and 1 or -1
			local step_w = math.max(1, math.floor(tonumber(size_options(cfg).step_width) or 4))
			local step_h = math.max(1, math.floor(tonumber(size_options(cfg).step_height) or 2))
			return apply_current_size(
				state.size_current.width + sign * step_w,
				state.size_current.height + sign * step_h
			)
		end
		if opts == "default" then
			return apply_current_size(state.size_preference.width, state.size_preference.height)
		end
		notify(
			"deeznuts.nvim resize expects a positive float factor, smaller, bigger, or default (got '" .. opts .. "')",
			vim.log.levels.ERROR
		)
		return false
	end
	opts = normalize_size_sugar(opts or {})
	local o_size = type(opts.size) == "table" and opts.size or nil
	if o_size and o_size.width ~= nil then
		state.size_preference.width = o_size.width
	end
	if o_size and o_size.height ~= nil then
		state.size_preference.height = o_size.height
	end
	state.config = vim.tbl_deep_extend("force", state.config, opts)
	ensure_size_options(state.config)
	ensure_colors_options(state.config)
	local adopted = clamped_size(
		(o_size and o_size.width ~= nil) and state.size_preference.width or state.size_current.width,
		(o_size and o_size.height ~= nil) and state.size_preference.height or state.size_current.height,
		state.config
	)
	state.size_current = adopted
	ensure_size_options(state.config).width, ensure_size_options(state.config).height = adopted.width, adopted.height
	if state.win and vim.api.nvim_win_is_valid(state.win) then
		M.start()
	end
	local hits = clamp_hits(
		(o_size and o_size.width ~= nil) and state.size_preference.width or state.size_current.width,
		(o_size and o_size.height ~= nil) and state.size_preference.height or state.size_current.height,
		adopted,
		state.config
	)
	if #hits > 0 then
		notify_debounced(
			"resize",
			"deeznuts.nvim resize reached "
				.. table.concat(hits, ", ")
				.. " - size: "
				.. adopted.width
				.. "x"
				.. adopted.height,
			vim.log.levels.WARN
		)
	end
	return true
end

---Whether a buffer matches the current attachment target.
local function attach_matches(buf, a)
	if a.bufnr then
		return buf == a.bufnr
	end
	return vim.bo[buf].filetype == a.filetype
end

---Returns a matching buffer (and its window) currently displayed, if any.
local function attach_visible_buf()
	local a = state.attach
	if not a then
		return nil, nil
	end
	for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
		if vim.api.nvim_win_is_valid(w) then
			local b = vim.api.nvim_win_get_buf(w)
			if b ~= state.buf and attach_matches(b, a) then
				return b, w
			end
		end
	end
	return nil, nil
end

---Starts/stops the donut so it is running exactly while a matching buffer
---is displayed. Called on BufEnter/WinEnter (and once from attach()).
---When the matched buffer lives in a floating window (e.g. neo-tree float)
---and no explicit zindex was given, the donut is raised above that window
---so it isn't painted underneath an opaque float.
local function attach_sync()
	local a = state.attach
	if not a then
		return
	end
	local vis, vis_win = attach_visible_buf()
	if vis then
		if a.active_buf ~= vis or not (state.win and vim.api.nvim_win_is_valid(state.win)) then
			a.active_buf = vis
			local start_opts = vim.tbl_extend("force", {}, a.opts)
			if start_opts.zindex == nil and vis_win then
				local ok, wcfg = pcall(vim.api.nvim_win_get_config, vis_win)
				if ok and wcfg.relative ~= "" then
					start_opts.zindex = (wcfg.zindex or 50) + 1
				end
			end
			M.start(start_opts)
		end
	elseif a.active_buf then
		a.active_buf = nil
		M.stop()
		state.config.zindex = a.opts.zindex -- undo auto-raise for manual starts
		-- Undo the forced background mode for manual starts (only when the
		-- config still carries it, so a mid-attach setup() mode survives).
		if a.prev_mode and state.config.mode == "background" then
			state.config.mode = a.prev_mode
		end
	end
end

---Detaches any previous attachment and stops the donut if it was
---auto-started. Safe to call when not attached.
function M.detach()
	local a = state.attach
	if not a then
		return
	end
	local was_active = a.active_buf ~= nil
	local want_zindex = a.opts.zindex
	local prev_mode = a.prev_mode
	state.attach = nil
	if state.attach_aug_id then
		pcall(vim.api.nvim_clear_autocmds, { group = state.attach_aug_id })
	end
	if was_active then
		M.stop()
		state.config.zindex = want_zindex -- undo auto-raise for manual starts
		if prev_mode and state.config.mode == "background" then
			state.config.mode = prev_mode -- undo forced background mode
		end
	end
end

---@return boolean attached
function M.is_attached()
	return state.attach ~= nil
end

---Whether a filetype is refused for automatic (no-target) attach.
---Config-only list (background_mode.exclude_filetypes); there is no per-call opt.
local function attach_ft_excluded(ft)
	if ft == "" or ft == "deeznuts_window" then
		return true
	end
	local list = background_mode_options(state.config).exclude_filetypes
	if type(list) == "table" then
		for _, e in ipairs(list) do
			if e == ft then
				return true
			end
		end
	end
	return false
end

---Attaches the donut to a buffer or filetype (e.g. a dashboard): the donut
---starts whenever a matching buffer is displayed, stops when you leave it,
---and detaches permanently when that buffer is closed/wiped. Attachment
---always forces background mode: there is no mode attach option (an
---opts.mode key is ignored, not passed through), so the donut overlays the
---attached buffer non-focusably instead of stealing focus as a float.
---Other extra opts are passed
---through to start() on every (re)appearance. Calling attach() again
---replaces the previous attachment. With no bufnr/filetype target, attaches
---automatically to the current buffer's filetype unless it is excluded via
---the background_mode.exclude_filetypes config.
---@param opts table|string|nil { bufnr?, filetype?, ...start_opts }, a filetype string, or nil
---@return boolean success
function M.attach(opts)
	if type(opts) == "string" then
		opts = { filetype = opts }
	end
	opts = opts or {}
	local bufnr = opts.bufnr or opts.buffer
	local filetype = opts.filetype
	if not bufnr and not filetype then
		-- Automatic attach: current buffer's filetype, unless excluded.
		local cur = vim.api.nvim_get_current_buf()
		local ft = vim.bo[cur].filetype
		if attach_ft_excluded(ft) then
			notify(
				"deeznuts.nvim attach: current filetype '" .. ft .. "' is excluded (or has no filetype)",
				vim.log.levels.WARN
			)
			return false
		end
		filetype = ft
	end
	if bufnr and not vim.api.nvim_buf_is_valid(bufnr) then
		notify("deeznuts.nvim attach: invalid buffer " .. tostring(bufnr), vim.log.levels.ERROR)
		return false
	end
	M.detach()

	local start_opts = {}
	for k, v in pairs(opts) do
		-- "mode" is deliberately not an attach option: attachment always
		-- forces background mode (below), so accepting it would only imply
		-- a choice that does not exist. Likewise a per-call
		-- "exclude_filetypes" opt does not exist (config-only, see
		-- background_mode.exclude_filetypes); strip both rather than merging them
		-- into the live config via start().
		if k ~= "bufnr" and k ~= "buffer" and k ~= "filetype" and k ~= "exclude_filetypes" and k ~= "mode" then
			start_opts[k] = v
		end
	end
	start_opts.mode = "background"
	state.attach = {
		bufnr = bufnr,
		filetype = filetype,
		opts = start_opts,
		active_buf = nil,
		prev_mode = state.config.mode,
	}

	if not state.attach_aug_id then
		state.attach_aug_id = vim.api.nvim_create_augroup("DeeznutsAttachAutocmds", { clear = false })
	end
	if state.attach_aug_id then
		vim.api.nvim_create_autocmd({ "BufEnter", "WinEnter" }, {
			group = state.attach_aug_id,
			callback = function()
				attach_sync()
			end,
		})
		vim.api.nvim_create_autocmd({ "BufWipeout", "BufDelete" }, {
			group = state.attach_aug_id,
			callback = function(ev)
				local a = state.attach
				if a and (ev.buf == a.bufnr or ev.buf == a.active_buf) then
					-- Deferred: tearing down inside the wipeout handler is
					-- fragile; detach on the next scheduled tick (the leave
					-- path via BufEnter/WinEnter stops the donut meanwhile).
					vim.schedule(function()
						if state.attach == a then
							M.detach()
							notify("deeznuts.nvim detached (attached buffer closed)", vim.log.levels.INFO)
						end
					end)
				end
			end,
		})
	end

	attach_sync()
	notify(
		"deeznuts.nvim attached to " .. (bufnr and ("buffer " .. bufnr) or ("filetype '" .. filetype .. "'")),
		vim.log.levels.INFO
	)
	return true
end

function M.setup(opts)
	state.fade_enabled = nil
	state.position_current = nil
	state.palette_spec_idx = 0
	state.palette_mode = "hl_groups"
	-- Deep-copy the defaults as the merge base: tbl_deep_extend would
	-- otherwise alias nested tables (background_mode/float_mode) from `defaults`
	-- into the live config, and mutators (set_corner, set_adapt_syntax)
	-- write through those tables -- corrupting the defaults for later
	-- setup() calls.
	state.config = vim.tbl_deep_extend("force", vim.deepcopy(defaults), opts or {})
	if type(state.config.background_mode) ~= "table" then
		state.config.background_mode = vim.deepcopy(defaults.background_mode)
	end
	if type(state.config.float_mode) ~= "table" then
		state.config.float_mode = vim.deepcopy(defaults.float_mode)
	end
	if type(state.config.colors) ~= "table" then
		state.config.colors = vim.deepcopy(defaults.colors)
	end
	-- Activate the first palette spec (or the built-in default spec when
	-- no presets are configured): copies its lists into the live config
	-- fields and derives the initial mode by precedence.
	apply_palette_spec(ensure_colors_options(state.config), palette_specs(state.config.colors)[1])
	-- Hard break (D5): hyphenated corner names are no longer accepted.
	local valid_corner = false
	for _, c in ipairs(corners) do
		if c == state.config.background_mode.corner then
			valid_corner = true
			break
		end
	end
	if not valid_corner then
		notify(
			"deeznuts.nvim corner must be one of: "
				.. table.concat(corners, " ")
				.. " (got '"
				.. tostring(state.config.background_mode.corner)
				.. "'); falling back to center",
			vim.log.levels.ERROR
		)
		state.config.background_mode.corner = "center"
	end
	-- setup() defines the preference size; current starts out adopting it.
	local sopts = ensure_size_options(state.config)
	state.size_preference = { width = sopts.width, height = sopts.height }
	state.size_current = clamped_size(sopts.width, sopts.height, state.config)
	sopts.width, sopts.height = state.size_current.width, state.size_current.height
end

return M
