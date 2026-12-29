-- Maven placeholders in application.yml (languages/java/placeholders.lua).
-- Run from the repo root:  nvim --headless -l tests/nvim/placeholders.lua
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
vim.opt.rtp:append(vim.fn.stdpath("data") .. "/site") -- the YAML parser
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. package.path

if not vim.treesitter.language.add("yaml") then
	print("skipped: no YAML parser")
	os.exit(0)
end

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end

local buf = vim.api.nvim_get_current_buf()
local function set(first, last, lines)
	vim.api.nvim_buf_set_lines(buf, first, last, false, lines)
end
local function broken()
	return vim.treesitter.get_parser(buf, "yaml"):parse(true)[1]:root():has_error()
end
local function is_key(row, col)
	vim.treesitter.get_parser(buf, "yaml"):parse(true)
	return vim.iter(vim.treesitter.get_captures_at_pos(buf, row, col)):any(function(c)
		return c.capture == "property"
	end)
end

set(0, -1, { "app:", "  näme: x", "  name: @project.name@", "  tags:", "    - @a@", "    - b", "server:", "  port: 8080" })
check("a placeholder breaks the YAML parser", broken(), true)

vim.api.nvim_buf_set_name(buf, vim.fn.tempname() .. "/application.yml")
vim.treesitter.start(buf, "yaml")
vim.cmd("runtime after/ftplugin/yaml.lua")
check("not in a Spring file", broken(), false)
check("keys after it are keys", { is_key(6, 0), is_key(7, 2) }, { true, true })

set(0, 0, { "# first", "url: @x@/@y@" })
check("after adding lines above", { broken(), is_key(1, 0), is_key(9, 2) }, { false, true, true })
set(1, 2, { "url: plain" })
check("after removing one", { broken(), is_key(1, 0), is_key(9, 2) }, { false, true, true })
set(0, -1, { "a: 1", "b: 2" })
check("after removing all", { broken(), is_key(1, 0) }, { false, true })
set(-1, -1, { "c: @z@", "d: 3" })
check("after adding one again", { broken(), is_key(3, 0) }, { false, true })

print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
