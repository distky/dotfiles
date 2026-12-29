-- New colors in a running Neovim (palette_reload.lua).
-- Run from the repo root:  nvim --headless -l tests/nvim/palette_reload.lua
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
-- A copy of what is needed, so the test can replace the palette
local config = vim.fn.tempname()
local path = config .. "/lua/distky/palette.lua"
vim.fn.mkdir(config .. "/lua/distky", "p")
vim.fn.mkdir(config .. "/colors", "p")
for _, file in ipairs({ "lua/distky/palette.lua", "lua/distky/palette_reload.lua", "colors/palette.lua" }) do
	assert(vim.uv.fs_copyfile(repo .. "/dot_config/nvim/" .. file, config .. "/" .. file))
end
vim.opt.rtp:prepend(config)
package.path = config .. "/lua/?.lua;" .. package.path

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end

local original = table.concat(vim.fn.readfile(path), "\n")
local function with_comment(color)
	return (original:gsub('comment = "#%x+"', ('comment = "%s"'):format(color)))
end
local function write(file, text)
	vim.fn.writefile(vim.split(text, "\n"), file)
end
-- As chezmoi does it: a new file takes the old one's place
local function replace(text)
	write(config .. "/draft", text)
	assert(vim.uv.fs_rename(config .. "/draft", path))
end
local function shown()
	return ("#%06X"):format(vim.api.nvim_get_hl(0, { name = "LineNr", link = false }).fg)
end
local function becomes(color)
	vim.wait(3000, function()
		return shown() == color
	end, 20)
	return shown()
end

local loads = 0
vim.api.nvim_create_autocmd("ColorScheme", {
	callback = function()
		loads = loads + 1
	end,
})

vim.cmd.colorscheme("palette")
require("distky.palette_reload").setup()
vim.wait(300) -- macOS may still report the files made above

replace(with_comment("#123456"))
check("a replaced palette shows", becomes("#123456"), "#123456")
replace(with_comment("#234567"))
check("and so does the next one", becomes("#234567"), "#234567")
write(path, with_comment("#345678"))
check("a palette written in place shows", becomes("#345678"), "#345678")

loads = 0
replace(with_comment("#345678"))
write(config .. "/lua/distky/other.lua", "return 1")
vim.wait(600)
check("the same palette, or another file, loads nothing", loads, 0)

for name, text in pairs({ ["a half-written"] = original:sub(1, 400), ["an empty"] = "", ["an incomplete"] = "return { dark = {}, light = {} }" }) do
	replace(text)
	vim.wait(600)
	check(name .. " palette keeps the old colors", shown(), "#345678")
end
replace(with_comment("#456789"))
check("a good one after it shows", becomes("#456789"), "#456789")

vim.cmd.colorscheme("habamax")
loads = 0
replace(with_comment("#56789A"))
vim.wait(600)
check("another colorscheme stays", { vim.g.colors_name, loads }, { "habamax", 0 })
vim.cmd.colorscheme("palette")
check("and ours has the new colors afterwards", shown(), "#56789A")

require("distky.palette_reload").stop()
vim.fn.delete(config, "rf")
print(("\n%d passed, %d failed"):format(passed, failures))
os.exit(failures == 0 and 0 or 1)
