-- The editing comforts in lua/distky/core/autocmds.lua.
-- Run from the repo root:  nvim --headless -l tests/nvim/autocmds.lua
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
dofile(repo .. "/dot_config/nvim/lua/distky/core/autocmds.lua")

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end

local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")
local lines = {}
for i = 1, 50 do
	lines[i] = "line " .. i
end

-- Leave a file on line 30, forget its buffer, and say where it opens again
local function reopened(name, text)
	local path = tmp .. "/" .. name
	vim.fn.writefile(lines, path)
	vim.cmd.edit(path)
	vim.api.nvim_win_set_cursor(0, { 30, 2 })
	vim.cmd("enew | bdelete #")
	vim.fn.writefile(text or lines, path)
	vim.cmd.edit(path)
	return vim.api.nvim_win_get_cursor(0)
end
check("a file reopens where it was left", reopened("a.txt"), { 30, 2 })
check("a commit message opens at its start", reopened("COMMIT_EDITMSG")[1], 1)
check("so does a file that is now too short", reopened("b.txt", { "one" })[1], 1)

vim.cmd("only | vsplit")
local function uneven()
	vim.cmd("vertical resize 10")
	return vim.api.nvim_get_current_win()
end
local function even(win)
	return vim.api.nvim_win_get_width(win) > 30
end
local a = uneven()
vim.cmd("tabnew | vsplit")
local b = uneven()
local tab = vim.api.nvim_get_current_tabpage()
vim.api.nvim_exec_autocmds("VimResized", {})
check("a resize evens the splits of every tab", { even(a), even(b) }, { true, true })
check("and stays in the tab", vim.api.nvim_get_current_tabpage(), tab)

-- Saving creates the folders that are missing
local deep = tmp .. "/new/deeper/file.txt"
vim.cmd("only | enew!")
vim.cmd.edit(deep)
vim.cmd("silent write")
check("saving creates the missing folders", vim.fn.filereadable(deep), 1)
vim.cmd("silent write " .. vim.fn.fnameescape(tmp .. "/other/copy.txt"))
check("so does writing to another path", vim.fn.filereadable(tmp .. "/other/copy.txt"), 1)
-- What the autocommand makes of a write, without anything writing
local function folder_made(name, buftype)
	vim.cmd.enew({ bang = true })
	vim.bo.buftype = buftype or ""
	vim.api.nvim_exec_autocmds("BufWritePre", { pattern = name })
	return vim.uv.fs_stat(tmp .. "/skipped") ~= nil
end
vim.cmd.cd(tmp)
check("not for a name with a scheme", {
	folder_made("oil://" .. tmp .. "/skipped/a"),
	folder_made("term://skipped/a"),
	folder_made("http://skipped/a"),
	vim.uv.fs_stat(tmp .. "/oil:") or vim.uv.fs_stat(tmp .. "/term:") or vim.uv.fs_stat(tmp .. "/http:") or false,
}, { false, false, false, false })
check("nor for a special buffer", folder_made(tmp .. "/skipped/a", "acwrite"), false)
check("but for a plain one", folder_made(tmp .. "/skipped/a"), true)

vim.fn.delete(tmp, "rf")
print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
