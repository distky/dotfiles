-- Asking before unsaved edits and terminals are lost (lua/distky/unsaved.lua), and
-- the saved-session keys that do (plugins/auto-session.lua), with a fake auto-session.
-- Run from the repo root:  nvim --headless -l tests/nvim/unsaved.lua
---@diagnostic disable: duplicate-set-field -- stand-ins replace real functions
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

local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")
vim.o.hidden = true
vim.g.mapleader = " "

local answer, prompt, loaded, notes = nil, nil, 0, {}
vim.notify = function(message)
	table.insert(notes, message)
end
vim.ui.select = function(items, opts, cb)
	prompt = opts.prompt
	for _, item in ipairs(items) do
		if item.text == answer then
			return cb(item)
		end
	end
	cb(nil)
end
package.loaded["auto-session"] = { setup = function() end }
for _, name in ipairs({ "SessionRestore", "AutoSession" }) do
	vim.api.nvim_create_user_command(name, function()
		loaded = loaded + 1
	end, { nargs = "*" })
end
require("distky.plugins.auto-session").config()
local function press(keys, with)
	answer, prompt, loaded, notes = with, nil, 0, {}
	vim.api.nvim_feedkeys(vim.keycode(keys), "xm", false)
	return { loaded, prompt }
end

check("nothing to lose: no question", press("<leader>wf"), { 1, nil })
vim.cmd.edit(tmp .. "/a.txt")
vim.api.nvim_buf_set_lines(0, 0, -1, false, { "edited" })
local question = "This Neovim has 1 unsaved file:"
check("wf asks about edits, and Cancel loads nothing", press("<leader>wf", "Cancel"), { 0, question })
check("so does wr", press("<leader>wr", "Cancel"), { 0, question })
check("saves first", press("<leader>wf", "Save all and load a session"), { 1, question })
check("to disk", vim.fn.readfile(tmp .. "/a.txt"), { "edited" })
vim.cmd.enew()
vim.api.nvim_buf_set_lines(0, 0, -1, false, { "no name" })
check("loads nothing when saving fails", press("<leader>wf", "Save all and load a session"), { 0, question })
check("and says why", (notes[1] or ""):find("E141") ~= nil, true)
check("discards when told to", press("<leader>wr", "Discard the edits and load a session"), { 1, question })
vim.bo.modified = false

vim.o.confirm = true
vim.cmd.edit(tmp .. "/a.txt")
vim.bo.readonly = true
vim.api.nvim_buf_set_lines(0, 0, -1, false, { "read-only" })
check("a read-only file fails, with no question from 'confirm'", press("<leader>wf", "Save all and load a session"), { 0, question })
check("and says why", (notes[1] or ""):find("E45") ~= nil, true)
check("'confirm' is back on", vim.o.confirm, true)
vim.bo.modified = false

vim.cmd.enew()
local job = vim.fn.jobstart({ "sleep", "30" }, { term = true })
check("asks about a terminal", press("<leader>wf", "Cancel"), { 0, "This Neovim has 1 running terminal:" })
check("closes it when told to", press("<leader>wf", "Close it and load a session")[1], 1)
vim.fn.jobstop(job)
vim.fn.jobwait({ job }, 1000)
check("a finished one is no loss", press("<leader>wf"), { 1, nil })

vim.fn.delete(tmp, "rf")
print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
