-- Benchmark script for deeznuts.nvim performance optimizations
-- Usage: nvim --headless -c "luafile benchmark.lua" -c "quit"

local function benchmark_render_performance()
	-- Load the plugin
	package.path = package.path .. ";./lua/?.lua;./lua/?/init.lua"
	local deeznuts = require("deeznuts")

	print("========================================")
	print("deeznuts.nvim Performance Benchmark")
	print("========================================\n")

	local configs = {
		{
			name = "Original (no optimizations)",
			config = {
				performance = {
					quality = "high",
					use_reciprocal_lut = false,
					early_culling = false,
				},
			},
		},
		{
			name = "Reciprocal LUT only",
			config = {
				performance = {
					quality = "high",
					use_reciprocal_lut = true,
					early_culling = false,
				},
			},
		},
		{
			name = "Early culling only",
			config = {
				performance = {
					quality = "high",
					use_reciprocal_lut = false,
					early_culling = true,
				},
			},
		},
		{
			name = "Low quality sampling",
			config = {
				performance = {
					quality = "low",
					use_reciprocal_lut = false,
					early_culling = false,
				},
			},
		},
		{
			name = "Ultra-low quality sampling",
			config = {
				performance = {
					quality = "ultra-low",
					use_reciprocal_lut = false,
					early_culling = false,
				},
			},
		},
		{
			name = "All optimizations (low quality)",
			config = {
				performance = {
					quality = "low",
					use_reciprocal_lut = true,
					early_culling = true,
				},
			},
		},
		{
			name = "All optimizations (ultra-low quality)",
			config = {
				performance = {
					quality = "ultra-low",
					use_reciprocal_lut = true,
					early_culling = true,
				},
			},
		},
	}

	local results = {}

	for _, test in ipairs(configs) do
		print(string.format("Testing: %s", test.name))

		-- Setup with test config
		deeznuts.setup(vim.tbl_deep_extend("force", {
			size = { width = 80, height = 40 },
			fps = 24,
		}, test.config))

		-- Warm-up: 10 frames
		for i = 1, 10 do
			deeznuts.start({ width = 80, height = 40 })
			vim.wait(10)
			deeznuts.stop()
		end

		-- Benchmark: 100 frames
		local start_time = vim.loop.hrtime()
		for _ = 1, 100 do
			deeznuts.start({ width = 80, height = 40 })
			vim.wait(1) -- Minimal wait to let the frame render
			deeznuts.stop()
		end
		local end_time = vim.loop.hrtime()

		local total_ms = (end_time - start_time) / 1000000
		local avg_frame_ms = total_ms / 100
		local fps = 1000 / avg_frame_ms

		table.insert(results, {
			name = test.name,
			quality = (test.config.performance and test.config.performance.quality) or "low",
			total_ms = total_ms,
			avg_frame_ms = avg_frame_ms,
			fps = fps,
		})

		print(string.format("  Total time: %.2f ms", total_ms))
		print(string.format("  Avg frame time: %.2f ms", avg_frame_ms))
		print(string.format("  Theoretical FPS: %.1f\n", fps))
	end

	-- Summary table
	print("\n========================================")
	print("Summary")
	print("========================================\n")
	print(string.format("%-40s %12s %12s %10s", "Configuration", "Avg Frame", "FPS", "Speedup"))
	print(string.rep("-", 76))

	local baseline = results[1].avg_frame_ms
	for _, result in ipairs(results) do
		local speedup = baseline / result.avg_frame_ms
		print(string.format("%-40s %10.2f ms %10.1f   %6.2fx", result.name, result.avg_frame_ms, result.fps, speedup))
	end

	print("\n========================================")
	print("Recommendations")
	print("========================================\n")

	-- Find best config for different FPS targets
	local targets = { 24, 30, 60 }
	for _, target_fps in ipairs(targets) do
		local target_ms = 1000 / target_fps
		-- Among configs that fit the target, prefer the highest density
		-- (high > low > ultra-low).
		local rank = { ["ultra-low"] = 1, low = 2, high = 3 }
		local best = nil
		for _, result in ipairs(results) do
			if result.avg_frame_ms <= target_ms then
				if not best or (rank[result.quality] or 2) > (rank[best.quality] or 2) then
					best = result
				end
			end
		end

		if best then
			print(string.format("For %d FPS: %s", target_fps, best.name))
		else
			print(string.format("For %d FPS: None of the configs can sustain this", target_fps))
		end
	end

	print("\n")
end

-- Run benchmark
local ok, err = pcall(benchmark_render_performance)
if not ok then
	print("Benchmark failed:", err)
	print(debug.traceback())
end
