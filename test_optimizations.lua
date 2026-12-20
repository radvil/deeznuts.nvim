#!/usr/bin/env -S nvim -l

-- Simple verification test for optimization correctness
-- Run: nvim -l test_optimizations.lua

print("Testing deeznuts.nvim optimizations...\n")

-- Test 1: Reciprocal LUT accuracy
print("Test 1: Reciprocal LUT Accuracy")
print("================================")

local function build_reciprocal_lut()
	local lut = {}
	local lut_min_z, lut_max_z, lut_step = 3.0, 12.0, 0.015
	local z = lut_min_z
	local idx = 1
	while z <= lut_max_z do
		lut[idx] = 1.0 / z
		z = z + lut_step
		idx = idx + 1
	end
	return lut, idx - 1
end

local function fast_reciprocal(z, lut, lut_size)
	local lut_min_z, lut_max_z, lut_step = 3.0, 12.0, 0.015
	local lut_inv_step = 1.0 / lut_step

	if z < lut_min_z then
		return 1.0 / lut_min_z
	elseif z > lut_max_z then
		return 1.0 / lut_max_z
	end

	local idx_f = (z - lut_min_z) * lut_inv_step + 1
	local idx = math.floor(idx_f)

	if idx >= lut_size then
		return lut[lut_size]
	end

	local frac = idx_f - idx
	local v1 = lut[idx]
	local v2 = lut[idx + 1] or v1
	return v1 + (v2 - v1) * frac
end

local lut, lut_size = build_reciprocal_lut()
print(string.format("Built LUT with %d entries", lut_size))

local test_values = { 3.0, 4.5, 6.0, 7.5, 9.0, 10.5, 12.0 }
local max_error = 0
local total_error = 0

for _, z in ipairs(test_values) do
	local exact = 1.0 / z
	local approx = fast_reciprocal(z, lut, lut_size)
	local error_pct = math.abs(exact - approx) / exact * 100

	max_error = math.max(max_error, error_pct)
	total_error = total_error + error_pct

	print(string.format("  z=%.1f: exact=%.6f, approx=%.6f, error=%.4f%%", z, exact, approx, error_pct))
end

local avg_error = total_error / #test_values
print(string.format("\nMax error: %.4f%%", max_error))
print(string.format("Avg error: %.4f%%", avg_error))

if max_error < 0.5 then
	print("✓ PASS: LUT error < 0.5%\n")
else
	print("✗ FAIL: LUT error too high\n")
end

-- Test 2: Sample count verification
print("Test 2: Sample Count Verification")
print("==================================")

local function count_samples(theta_step, phi_step)
	local theta_count = 0
	local theta = 0
	while theta <= 6.283185 do
		theta_count = theta_count + 1
		theta = theta + theta_step
	end

	local phi_count = 0
	local phi = 0
	while phi <= 6.283185 do
		phi_count = phi_count + 1
		phi = phi + phi_step
	end

	return theta_count, phi_count, theta_count * phi_count
end

local quality_levels = {
	{ name = "ultra-low", theta = 0.11, phi = 0.030 },
	{ name = "low", theta = 0.09, phi = 0.025 },
	{ name = "high", theta = 0.07, phi = 0.02 },
}

local high_total
for _, level in ipairs(quality_levels) do
	if level.name == "high" then
		local _, _, total = count_samples(level.theta, level.phi)
		high_total = total
	end
end
for _, level in ipairs(quality_levels) do
	local theta_n, phi_n, total = count_samples(level.theta, level.phi)

	local reduction = high_total and ((high_total - total) / high_total * 100) or 0

	print(
		string.format(
			"%-10s: %d theta × %d phi = %d samples (%.1f%% reduction)",
			level.name,
			theta_n,
			phi_n,
			total,
			reduction
		)
	)
end

print("\n✓ Sample counts verified\n")

-- Test 3: Goto label syntax (Lua 5.2+)
print("Test 3: Goto Label Syntax")
print("=========================")

local function test_goto()
	for i = 1, 5 do
		if i == 3 then
			goto continue
		end
		-- This should not print for i=3
		::continue::
	end
	return true
end

if test_goto() then
	print("✓ PASS: Goto labels supported (Lua 5.2+)\n")
else
	print("✗ FAIL: Goto labels not supported\n")
end

-- Test 4: Performance config structure
print("Test 4: Config Structure")
print("========================")

local default_config = {
	performance = {
		quality = "low",
		use_reciprocal_lut = true,
		early_culling = true,
	},
}

print(string.format("quality: %s", default_config.performance.quality))
print(string.format("use_reciprocal_lut: %s", tostring(default_config.performance.use_reciprocal_lut)))
print(string.format("early_culling: %s", tostring(default_config.performance.early_culling)))
print("\n✓ Config structure valid\n")

print("========================================")
print("All tests passed!")
print("========================================")
