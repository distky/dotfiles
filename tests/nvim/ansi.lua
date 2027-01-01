-- ANSI codes becoming highlights (lua/distky/debug/ansi.lua).
-- Run from the repo root:  nvim --headless -l tests/nvim/ansi.lua
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
-- The runtimepath loader runs before package.path, so put the source tree first
-- or require() finds the deployed ~/.config/nvim copy instead.
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. package.path

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end

local ansi = require("distky.debug.ansi")
local ESC = "\27"

-- The text, then each highlighted part as "text=group".
local function parsed(text, state)
	local plain, spans = ansi.parse(text, state)
	local out = { plain }
	for _, span in ipairs(spans) do
		table.insert(out, plain:sub(span[1] + 1, span[2]) .. "=" .. span[3])
	end
	return out
end

check("plain text", parsed("a [31m b"), { "a [31m b" })
check("a color and its end", parsed("a \27[31mb\27[0m c"), { "a b c", "b=Ansi_fg_1" })
check("empty reset", parsed("\27[31ma\27[mb"), { "ab", "a=Ansi_fg_1" })
check("bright, background", parsed("\27[91;102ma"), { "a", "a=Ansi_bg_10_fg_9" })
check("bold off keeps the color", parsed("\27[1;31ma\27[22mb"), { "ab", "a=Ansi_bold_true_fg_1", "b=Ansi_fg_1" })
check("default color keeps bold", parsed("\27[1;31ma\27[39mb"), { "ab", "a=Ansi_bold_true_fg_1", "b=Ansi_bold_true" })
check("256 colors", parsed("\27[38;5;196ma\27[38;5;244mb\27[38;5;2mc"), {
	"abc",
	"a=Ansi_fg_ff0000",
	"b=Ansi_fg_808080",
	"c=Ansi_fg_2",
})
check("true color, then bold", parsed("\27[38;2;1;2;255;1ma"), { "a", "a=Ansi_bold_true_fg_0102ff" })
check("true color with colons", parsed("\27[38:2::1:2:3ma\27[48:2:1:2:3mb"), {
	"ab",
	"a=Ansi_fg_010203",
	"b=Ansi_bg_010203_fg_010203",
})
check("underline color isn't a style", parsed("\27[58;5;1ma"), { "a" })
check("broken colors are ignored", parsed("\27[38;5ma\27[38;2;999;0;0mb\27[38mc"), { "abc" })

check("clear screen, cursor, private modes", parsed("\27[2J\27[H\27[?25la\27[1Kb\27[>4;1mc"), { "abc" })
check("a title", parsed("\27]0;my title\7a"), { "a" })
check("a link keeps its text", parsed("\27]8;;http://x\27\\text\27]8;;\27\\."), { "text." })
check("character set, reset", parsed("\27(Ba\27cb"), { "ab" })
check("a stray ESC", parsed("a\27\nb"), { "a\nb" })

for _, code in ipairs({ "\27[1;31m", "\27[38;2;1;2;3m", "\27]0;title\27\\\27[31m", "\27(B\27[31m" }) do
	local whole = parsed("a" .. code .. "b")
	for cut = 1, #code do
		local state = ansi.state()
		local first = ansi.parse("a" .. code:sub(1, cut), state)
		local rest = parsed(code:sub(cut + 1) .. "b", state)
		if first ~= "a" or rest[1] ~= "b" or rest[2] ~= whole[2] then
			check("cut " .. vim.inspect(code) .. " at " .. cut, { first, rest }, whole)
		end
	end
end
check("codes cut anywhere", true, true)
local state = ansi.state()
ansi.parse(ESC .. "]" .. ("x"):rep(5000), state)
check("an endless code is let go", state.held, "")

check("windows line ends", parsed("\27[31ma\r\nb"), { "a\nb", "a\nb=Ansi_fg_1" })
check("with a code inside", parsed("\27[31ma\r\27[0m\nb"), { "a\nb", "a=Ansi_fg_1" })

-- in a buffer
local buf = vim.api.nvim_create_buf(false, true)
ansi.fill(buf, "é \27[31mred\nmore\27[0m\n\n\27[32mgreen\27[0m")
check("lines", vim.api.nvim_buf_get_lines(buf, 0, -1, false), { "é red", "more", "", "green" })
local marks = { { 0, 3, 1, 4, "Ansi_fg_1" }, { 3, 0, 3, 5, "Ansi_fg_2" } }
check("highlights over lines", ansi.read(buf), marks)
ansi.clear(buf)
ansi.place(buf, marks)
check("read and put back", ansi.read(buf), marks)

-- the 16 basic colors are the colorscheme's
vim.o.termguicolors = true
local function red()
	return ("#%06x"):format(vim.api.nvim_get_hl(0, { name = "Ansi_fg_1" }).fg or 0)
end
for _, appearance in ipairs({ "dark", "light" }) do
	vim.o.background = appearance
	vim.cmd.colorscheme("palette")
	check("red in " .. appearance, red(), vim.g.terminal_color_1:lower())
end

print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
