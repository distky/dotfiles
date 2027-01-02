-- Which nodes flash's treesitter jump offers, innermost first (lua/distky/plugins/flash.lua).
-- Run from the repo root:  nvim --headless -l tests/nvim/flash.lua
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
vim.opt.rtp:append(vim.fn.stdpath("data") .. "/site") -- the installed parsers
vim.opt.rtp:append(vim.fn.stdpath("data") .. "/lazy/flash.nvim")

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end

local spec = dofile(repo .. "/dot_config/nvim/lua/distky/plugins/flash.lua")
if spec.config then
	spec.config(nil, spec.opts)
end

-- The line ranges offered at the cursor, and whether only the innermost is the deepest and first
local function offered(filetype, lines, pos)
	local buf = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	vim.bo[buf].filetype = filetype
	vim.api.nvim_win_set_buf(0, buf)
	vim.api.nvim_win_set_cursor(0, pos)
	local ranges, ordered = {}, true
	for i, match in ipairs(require("flash.plugins.treesitter").get_nodes(0)) do
		local range = match.pos[1] .. "-" .. match.end_pos[1]
		if ranges[#ranges] ~= range then
			ranges[#ranges + 1] = range
		end
		ordered = ordered and match.first == (i == 1) and (i > 1 or match.depth > 0)
	end
	return ranges, ordered
end

local code = { "const a = 1", "function f() {", "  return a", "}", "const b = 2" }
local svelte = vim.list_extend({ '<script lang="ts">' }, code)
vim.list_extend(svelte, { "</script>", "<p>{a}</p>", "<p>{b}</p>" })

local ranges, ordered = offered("svelte", svelte, { 3, 0 })
check("function in a script", vim.list_slice(ranges, 1, 1), { "3-5" })
check("then its parents, nothing beside them", ranges[#ranges], "1-9")
check("innermost is marked first and deepest", ordered, true)
check("no unrelated expression", vim.list_contains(ranges, "8-8") or vim.list_contains(ranges, "9-9"), false)
check("expression in the markup", offered("svelte", svelte, { 8, 4 })[1], "8-8")
check("plain TypeScript", (offered("typescript", code, { 2, 0 })), { "2-4", "1-5" })
check("blank line above the code", #offered("typescript", { "", "const a = 1" }, { 1, 0 }) > 0, true)

print(("\n%d passed, %d failed"):format(passed, failures))
os.exit(failures == 0 and 0 or 1)
