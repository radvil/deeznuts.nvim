if vim.g.loaded_deeznuts then
	return
end

vim.g.loaded_deeznuts = true

local function deeznuts()
	return require("deeznuts")
end

local function size_opts(fargs, first)
	local opts = {}
	if fargs[first] then
		opts.width = tonumber(fargs[first])
	end
	if fargs[first + 1] then
		opts.height = tonumber(fargs[first + 1])
	end
	return opts
end

local function background_mode_preset()
	deeznuts().start({
		mode = "background",
		background_mode = { adapt_syntax = true, winblend = 100, corner = "center" },
		size = { width = 80, height = 80 },
		colors = { palette_presets = { { hl_groups = { "Function", "Keyword", "Type" } } } },
		-- colors = { palette_presets = { { hex = { "#ff595e", "#ffca3a", "#1982c4" } } } },
	})
end

-- Help float (:Deeznuts help): a centered, focusable scratch window that
-- persists until dismissed (q/<Esc>/<CR>), instead of a transient notify.
local help_win, help_prev_win = nil, nil

local function close_help()
	if help_win and vim.api.nvim_win_is_valid(help_win) then
		local win = help_win
		help_win = nil
		vim.api.nvim_win_close(win, true)
	end
	if help_prev_win and vim.api.nvim_win_is_valid(help_prev_win) then
		vim.api.nvim_set_current_win(help_prev_win)
	end
	help_prev_win = nil
end

local function show_help(lines)
	if help_win and vim.api.nvim_win_is_valid(help_win) then
		vim.api.nvim_set_current_win(help_win)
		return
	end
	help_prev_win = vim.api.nvim_get_current_win()
	local buf = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	vim.bo[buf].buftype = "nofile"
	vim.bo[buf].bufhidden = "wipe"
	vim.bo[buf].swapfile = false
	local width, height = 0, #lines
	for _, line in ipairs(lines) do
		width = math.max(width, vim.fn.strdisplaywidth(line))
	end
	width = math.min(width + 2, math.max(10, vim.o.columns - 4))
	height = math.min(height, math.max(1, vim.o.lines - 4))
	local win = vim.api.nvim_open_win(buf, true, {
		relative = "editor",
		width = width,
		height = height,
		row = math.max(0, math.floor((vim.o.lines - height) / 2)),
		col = math.max(0, math.floor((vim.o.columns - width) / 2)),
		style = "minimal",
		border = "rounded",
		title = " deeznuts.nvim help ",
		title_pos = "center",
		zindex = 100,
	})
	help_win = win
	for _, key in ipairs({ "q", "<Esc>", "<CR>" }) do
		vim.keymap.set("n", key, close_help, { buffer = buf, silent = true, nowait = true })
	end
	vim.api.nvim_create_autocmd("WinClosed", {
		pattern = tostring(win),
		once = true,
		callback = function()
			if help_win == win then
				help_win = nil
				help_prev_win = nil
			end
		end,
	})
end

-- Subcommand dispatch table (canonical names only; no aliases).
local subcommands = {
	["start"] = function(cmd)
		deeznuts().start(size_opts(cmd.fargs, 2))
	end,
	["stop"] = function()
		deeznuts().stop()
	end,
	-- step = advance animation frames by a signed integer count while
	-- paused (default 1 forward; negative = back). It never moves the
	-- window (window position: :Deeznuts position / :DeeznutsCycle position).
	["step"] = function(cmd)
		local arg = cmd.fargs[2]
		local frames = arg and tonumber(arg) or nil
		if (arg ~= nil and (frames == nil or frames % 1 ~= 0)) or cmd.fargs[3] ~= nil then
			deeznuts().notify(
				"deeznuts.nvim usage: :Deeznuts step [frames] (integer, default 1; negative = back; window movement: :Deeznuts position <corner>)",
				vim.log.levels.ERROR
			)
			return
		end
		deeznuts().step(frames)
	end,
	["background_mode"] = function()
		background_mode_preset()
	end,
	-- move = shift the background overlay by whole cells (background mode
	-- only; M.move rejects float mode). No plugin keymaps: users bind their
	-- own keys to this command / M.move.
	["move"] = function(cmd)
		local dir, cells_arg = cmd.fargs[2], cmd.fargs[3]
		local cells = cells_arg and tonumber(cells_arg) or nil
		if
			(dir ~= "up" and dir ~= "down" and dir ~= "left" and dir ~= "right")
			or (cells_arg ~= nil and (cells == nil or cells % 1 ~= 0 or cells < 1))
			or cmd.fargs[4] ~= nil
		then
			deeznuts().notify(
				"deeznuts.nvim usage: :Deeznuts move <up|down|left|right> [cells] (background mode only)",
				vim.log.levels.ERROR
			)
			return
		end
		deeznuts().move(dir, cells)
	end,
	["resize"] = function(cmd)
		local a = cmd.fargs[2]
		local factor = a and tonumber(a) or nil
		if not factor or factor <= 0 then
			deeznuts().notify(
				"deeznuts.nvim usage: :Deeznuts resize <float> (e.g. :Deeznuts resize 1.5)",
				vim.log.levels.ERROR
			)
			return
		end
		deeznuts().resize(factor)
	end,

	["position"] = function(cmd)
		local p = cmd.fargs[2]
		if p then
			deeznuts().set_corner(p)
		else
			deeznuts().notify(
				"usage: :Deeznuts position <center|top_right|bottom_right|bottom_left|top_left>",
				vim.log.levels.ERROR
			)
		end
	end,
	["attach"] = function(cmd)
		local ft = cmd.fargs[2]
		if ft then
			deeznuts().attach({ filetype = ft })
		else
			-- No argument: auto-attach to the current buffer's filetype
			-- (unless excluded via background_mode.exclude_filetypes config).
			deeznuts().attach()
		end
	end,
	["detach"] = function()
		deeznuts().detach()
	end,
	["help"] = function()
		show_help({
			"deeznuts.nvim commands (:Deeznuts <subcommand>):",
			"  (bare / <width> <height>)  toggle deeznuts",
			"  start [width height]         stop",
			"  step [n]                     advance n frames (while paused; n<0 = back; window position unchanged)",
			"  resize <float>               scale current size by factor (e.g. 1.5)",
			"  background_mode              background coding preset (80x80, winblend=100)",
			"  attach [filetype]            spin only while a matching buffer is shown (no arg = current filetype)",
			"  position <corner>            set deeznuts to a named corner/center position",
			"  move <up|down|left|right> [n]  shift background overlay n cells (background mode only; bind your own keys to it)",
			"  help                         this help",
			"  :DeeznutsToggle [show|pause|colorscheme|blend|fade_level]",
			"      show (default) show/hide (adopts current size/colors/position/blend/fade),",
			"      pause toggle pause, colorscheme toggle hl_groups/hex palette,",
			"      blend toggle syntax adaptation, fade_level toggle visible-glyph fade",
			"  :DeeznutsCycle [position [clockwise|counter_clockwise]] (default clockwise)",
			"  :DeeznutsCycle fade_level [1|-1]   fade glyphs +0.1 / -0.1 (default 1)",
			"  :DeeznutsCycle palette [1|-1]    palette forward/back (default 1)",
			"  :DeeznutsCycle size [smaller|bigger|default] (default: reset to preference size)",
			"",
			"  q / <Esc> / <CR> closes this help",
		})
	end,
}

local subcommand_names = {}
for name in pairs(subcommands) do
	subcommand_names[#subcommand_names + 1] = name
end
table.sort(subcommand_names)

-- Usage: :Deeznuts [subcommand|width [height]]
-- Bare :Deeznuts and :Deeznuts <width> <height> keep the historical toggle behavior.
vim.api.nvim_create_user_command("Deeznuts", function(cmd)
	local first = cmd.fargs[1]
	if first == nil or tonumber(first) then
		deeznuts().toggle(size_opts(cmd.fargs, 1))
		return
	end
	local name = first
	local sub = subcommands[name]
	if sub then
		sub(cmd)
		return
	end
	deeznuts().notify("deeznuts.nvim: unknown subcommand '" .. first .. "' (try :Deeznuts help)", vim.log.levels.ERROR)
end, {
	nargs = "*",
	desc = "Deeznuts: toggle (bare/width height) or subcommand: " .. table.concat(subcommand_names, " "),
	complete = function(arglead, cmdline)
		-- Parse the words before the arg being completed directly from the
		-- command line (robust to cursorpos conventions in getcompletion).
		local words = vim.split(cmdline, "%s+", { trimempty = true })
		local prior, current
		if cmdline:sub(-1) == " " or cmdline:sub(-1) == "\t" then
			prior, current = words, ""
		elseif #words > 0 then
			current = words[#words]
			prior = {}
			for i = 1, #words - 1 do
				prior[#prior + 1] = words[i]
			end
		else
			prior, current = {}, ""
		end
		local prefix = arglead ~= "" and arglead or current

		if #prior == 2 and prior[2] == "position" then
			-- :Deeznuts position <corner> — complete corner names
			local out = {}
			for _, name in ipairs({ "top_right", "bottom_right", "bottom_left", "top_left", "center" }) do
				if vim.startswith(name, prefix) then
					out[#out + 1] = name
				end
			end
			return out
		end
		if #prior == 2 and prior[2] == "move" then
			-- :Deeznuts move <direction> [cells] — complete directions
			local out = {}
			for _, name in ipairs({ "up", "down", "left", "right" }) do
				if vim.startswith(name, prefix) then
					out[#out + 1] = name
				end
			end
			return out
		end
		if #prior == 2 and prior[2] == "attach" then
			-- :Deeznuts attach <filetype> — complete filetypes of loaded buffers
			local seen, out = {}, {}
			for _, b in ipairs(vim.api.nvim_list_bufs()) do
				local ft = vim.bo[b].filetype
				if ft ~= "" and not seen[ft] and vim.startswith(ft, prefix) then
					seen[ft] = true
					out[#out + 1] = ft
				end
			end
			return out
		end
		if #prior ~= 1 then
			return {}
		end
		local out = {}
		for _, name in ipairs(subcommand_names) do
			if vim.startswith(name, prefix) then
				out[#out + 1] = name
			end
		end
		return out
	end,
})

-- :DeeznutsToggle [show|pause|colorscheme|blend|fade_level]
-- No argument defaults to "show" (the toggle() show/hide behavior, which
-- adopts the current size/colors/position/blend/fade state on show).
local toggle_arg_names = { "show", "pause", "colorscheme", "blend", "fade_level" }
local toggle_actions = {
	show = function()
		deeznuts().toggle()
	end,
	pause = function()
		deeznuts().toggle_pause()
	end,
	colorscheme = function()
		deeznuts().toggle_palette()
	end,
	blend = function()
		deeznuts().toggle_adapt_syntax()
	end,
	fade_level = function()
		deeznuts().toggle_fade_level()
	end,
}
vim.api.nvim_create_user_command("DeeznutsToggle", function(cmd)
	local arg = cmd.fargs[1] or "show"
	local action = toggle_actions[arg]
	if action then
		action()
		return
	end
	deeznuts().notify(
		"deeznuts.nvim :DeeznutsToggle expects " .. table.concat(toggle_arg_names, "|") .. " (got '" .. arg .. "')",
		vim.log.levels.ERROR
	)
end, {
	nargs = "?",
	desc = "DeeznutsToggle [show|pause|colorscheme|blend|fade_level] (no arg = show)",
	complete = function(arglead)
		local out = {}
		for _, name in ipairs(toggle_arg_names) do
			if vim.startswith(name, arglead) then
				out[#out + 1] = name
			end
		end
		return out
	end,
})

-- :DeeznutsCycle [position [clockwise|counter_clockwise]] | fade_level [1|-1] | palette [1|-1] | size [smaller|bigger|default]
--   position ...  cycle window position (direction defaults to clockwise;
--                 bare :DeeznutsCycle with no args is position clockwise)
--   fade_level [1|-1]   fade glyphs +0.1 / -0.1 (no direction defaults to 1)
--   palette [1|-1]      palette forward/back (no direction defaults to 1)
--   size [smaller|bigger|default]  step/reset the current size via the same
--                 core resize path as :Deeznuts resize <float> (no direction
--                 defaults to default: reset to the preference size)
vim.api.nvim_create_user_command("DeeznutsCycle", function(cmd)
	local what, dir = cmd.fargs[1], cmd.fargs[2]
	if what == nil then
		deeznuts().cycle_corner() -- bare: position, clockwise by default
	elseif what == "position" and (dir == nil or dir == "clockwise" or dir == "counter_clockwise") then
		deeznuts().cycle_corner(dir) -- nil direction defaults to clockwise in the API
	elseif what == "fade_level" and (dir == nil or dir == "1" or dir == "-1") then
		deeznuts().adjust_fade_level(dir == "-1" and -0.1 or 0.1) -- nil direction defaults to 1
	elseif what == "palette" and (dir == nil or dir == "1" or dir == "-1") then
		deeznuts().cycle_palette(dir == "-1" and -1 or 1) -- nil direction defaults to 1
	elseif what == "size" and (dir == nil or dir == "smaller" or dir == "bigger" or dir == "default") then
		deeznuts().resize(dir or "default") -- nil direction defaults to default (reset to preference)
	else
		deeznuts().notify(
			"deeznuts.nvim usage: :DeeznutsCycle [position [clockwise|counter_clockwise]]"
				.. " | :DeeznutsCycle fade_level [1|-1] | :DeeznutsCycle palette [1|-1]"
				.. " | :DeeznutsCycle size [smaller|bigger|default]",
			vim.log.levels.ERROR
		)
	end
end, {
	nargs = "*",
	desc = "DeeznutsCycle [position [clockwise|counter_clockwise]] | fade_level [1|-1] | palette [1|-1] | size [smaller|bigger|default]",
	complete = function(arglead, cmdline)
		local words = vim.split(cmdline, "%s+", { trimempty = true })
		local prior, current
		if cmdline:sub(-1) == " " or cmdline:sub(-1) == "\t" then
			prior, current = words, ""
		elseif #words > 0 then
			current = words[#words]
			prior = {}
			for i = 1, #words - 1 do
				prior[#prior + 1] = words[i]
			end
		else
			prior, current = {}, ""
		end
		local prefix = arglead ~= "" and arglead or current
		local candidates
		if #prior == 1 then
			candidates = { "position", "fade_level", "palette", "size" }
		elseif #prior == 2 and prior[2] == "position" then
			candidates = { "clockwise", "counter_clockwise" }
		elseif #prior == 2 and (prior[2] == "fade_level" or prior[2] == "palette") then
			candidates = { "1", "-1" }
		elseif #prior == 2 and prior[2] == "size" then
			candidates = { "smaller", "bigger", "default" }
		else
			return {}
		end
		local out = {}
		for _, name in ipairs(candidates) do
			if vim.startswith(name, prefix) then
				out[#out + 1] = name
			end
		end
		return out
	end,
})
