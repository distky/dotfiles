-- The editing keys in lua/distky/core/keymaps.lua.
-- Run from the repo root:  nvim --headless -l tests/nvim/keymaps.lua
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")

-- a clipboard of our own, which counts what reaches it
local copies = 0
local function copy()
	copies = copies + 1
end
local function paste()
	return { { "" }, "v" }
end
vim.g.clipboard = { name = "fake", copy = { ["+"] = copy, ["*"] = copy }, paste = { ["+"] = paste, ["*"] = paste } }
vim.o.clipboard = "unnamedplus"

local closed = 0
_G.Snacks = {
	bufdelete = function()
		closed = closed + 1
	end,
}
dofile(repo .. "/dot_config/nvim/lua/distky/core/keymaps.lua")

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end

local function press(keys)
	vim.v.errmsg = ""
	vim.api.nvim_feedkeys(vim.keycode(keys), "xt", false)
end
local function lines()
	return vim.api.nvim_buf_get_lines(0, 0, -1, false)
end
local function cursor()
	return vim.api.nvim_win_get_cursor(0)
end
local function set(text, row, col)
	vim.cmd("enew!")
	vim.api.nvim_buf_set_lines(0, 0, -1, false, text)
	vim.api.nvim_win_set_cursor(0, { row or 1, col or 0 })
end
local abcd = { "a", "b", "c", "d" }

set(abcd)
press("<A-j>")
check("<A-j> moves the line down", { lines(), cursor() }, { { "b", "a", "c", "d" }, { 2, 0 } })
press("<A-k>")
check("<A-k> moves it up", { lines(), cursor() }, { abcd, { 1, 0 } })
press("∆")
check("so does what Option+j types without Alt", { lines(), cursor() }, { { "b", "a", "c", "d" }, { 2, 0 } })
press("˚")
check("and Option+k", { lines(), cursor() }, { abcd, { 1, 0 } })
press("2<A-j>")
check("with a count", lines(), { "b", "c", "a", "d" })
press("9<A-j>")
check("a count stops at the last line", lines(), { "b", "c", "d", "a" })
press("<A-j>")
check("no error at the last line", { lines(), vim.v.errmsg }, { { "b", "c", "d", "a" }, "" })
press("9<A-k>")
press("<A-k>")
check("nor at the first", { lines(), vim.v.errmsg }, { { "a", "b", "c", "d" }, "" })

set(abcd, 1)
press("Vj<A-j>")
check("the selected lines move down", lines(), { "c", "a", "b", "d" })
check("and stay selected", { vim.fn.mode(), vim.fn.line("v"), vim.fn.line(".") }, { "V", 2, 3 })
press("<A-k>")
check("and move up", { lines(), vim.fn.line("v"), vim.fn.line(".") }, { abcd, 1, 2 })
press("<A-k>")
check("no error at the first line", { lines(), vim.fn.mode(), vim.v.errmsg }, { abcd, "V", "" })
press("5<A-j>")
check("a selection takes a count", lines(), { "c", "d", "a", "b" })
press("<A-j>")
check("no error at the last line", { lines(), vim.v.errmsg }, { { "c", "d", "a", "b" }, "" })
press("<Esc>")

set(abcd, 2)
press("i<A-j>X<Esc>")
check("<A-j> in insert mode moves and goes on inserting", lines(), { "a", "c", "Xb", "d" })
set(abcd, 2)
press("A<A-k>X<Esc>")
check("<A-k> keeps the cursor at the end of the line", lines(), { "bX", "a", "c", "d" })

set({ "if x then", "a()", "end", "b()" }, 4, 1)
vim.bo.filetype = "lua"
vim.cmd("runtime! indent/lua.vim")
vim.bo.shiftwidth, vim.bo.expandtab = 2, true
press("2<A-k>")
check("the moved line is reindented", lines(), { "if x then", "  b()", "a()", "end" })
check("and the cursor stays on its character", cursor(), { 2, 3 })
press("u")
check("one undo takes back both", lines(), { "if x then", "a()", "end", "b()" })

set({ "- one", "    nested", "- two" }, 2)
press("<A-k>")
check("without indent rules the indent stays", lines(), { "    nested", "- one", "- two" })

check("moving lines copies nothing", copies, 0)

set(abcd, 1)
vim.bo.shiftwidth, vim.bo.expandtab = 2, true
press("Vj>")
check("> keeps the selection", { lines()[2], vim.fn.mode(), vim.fn.line("v"), vim.fn.line(".") }, { "  b", "V", 1, 2 })
press("><")
check("and so does <", { lines()[2], vim.fn.mode() }, { "  b", "V" })
press("<Esc>")

local diagnostics = {}
for lnum, severity in ipairs({ "HINT", "ERROR", "WARN", "ERROR" }) do
	diagnostics[lnum] = { lnum = lnum - 1, col = 0, message = severity, severity = vim.diagnostic.severity[severity] }
end
set(abcd)
vim.diagnostic.set(vim.api.nvim_create_namespace("test"), 0, diagnostics)
local jumped = {}
vim.diagnostic.config({
	jump = {
		on_jump = function(d)
			table.insert(jumped, d.message)
		end,
	},
})
press("]e")
local first = cursor()[1]
press("]e")
local second = cursor()[1]
press("[e")
check("]e and [e go from error to error", { first, second, cursor()[1] }, { 2, 4, 2 })
vim.wait(100, function()
	return #jumped == 3
end)
check("running on_jump, as ]d does", jumped, { "ERROR", "ERROR", "ERROR" })

vim.g.mapleader = " "
press("<Space>q")
check("<leader>q closes the file through Snacks", closed, 1)
vim.bo.buftype = "nofile"
press("<Space>q")
check("but leaves the file tree and panels alone", closed, 1)

print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
