-- Stopping idle language servers (lua/distky/lsp_idle.lua), with an in-process server.
-- Run from the repo root:  nvim --headless -l tests/nvim/lsp_idle.lua
---@diagnostic disable: duplicate-set-field -- stand-ins replace real functions
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
-- The runtimepath loader runs before package.path, so put the source tree first
-- or require() finds the deployed ~/.config/nvim copy instead.
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. package.path

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name)
end

local function server(dispatchers)
	local closing = false
	return {
		request = function(method, _, cb)
			cb(nil, method == "initialize" and { capabilities = {} } or vim.NIL)
			return true, 1
		end,
		notify = function(method)
			if method == "exit" then
				closing = true
				dispatchers.on_exit(0, 0)
			end
			return true
		end,
		is_closing = function()
			return closing
		end,
		terminate = function()
			closing = true
		end,
	}
end

local IDLE = 100
local idle = require("distky.lsp_idle")
idle.setup(IDLE)
local held = false
idle.hold(function(client)
	return held and client.name == "fake"
end)

vim.o.hidden = true
vim.lsp.config("fake", { cmd = server, filetypes = { "fake" } })
vim.lsp.enable("fake")
vim.cmd("edit shown.fake | setfiletype fake")
local shown = vim.api.nvim_get_current_buf()

local function running()
	return #vim.lsp.get_clients({ name = "fake" }) == 1
end
local function after(ms)
	vim.wait(ms, function()
		return false
	end)
	return running()
end

vim.wait(1000, running)
check("starts", running(), true)
check("a visible buffer keeps it", after(IDLE * 4), true)
held = true
vim.cmd("enew")
check("a held server is kept while hidden", after(IDLE * 4), true)
held = false
check("and stops once let go, with no other event", after(IDLE * 4), false)
vim.cmd.buffer(shown)
vim.wait(1000, running)
check("showing the buffer again restarts it", running(), true)
vim.cmd("enew")
check("hidden and not held: stops", after(IDLE * 4), false)

-- A live session that nobody is attached to
local live = require("distky.live_sessions")
local detached = false
live.detached = function()
	return detached
end
local left, returned = 0, 0
idle.while_detached(function()
	left = left + 1
end, function()
	returned = returned + 1
end)
local function leave()
	detached = true
	vim.api.nvim_exec_autocmds("UILeave", {})
end
local function come_back()
	detached = false
	vim.api.nvim_exec_autocmds("UIEnter", {})
end
vim.cmd.buffer(shown)
vim.wait(1000, running)
leave()
after(IDLE / 2)
come_back()
check("coming back in time keeps the server", after(IDLE * 4), true)
check("and rests nothing", left, 0)
leave()
check("a detached session's visible buffer loses it", after(IDLE * 5), false)
check("other things rest too, again each time", left >= 2, true)
come_back()
vim.wait(1000, running)
check("coming back restarts it", running(), true)
local before = left
after(IDLE * 4)
check("and ends the rest", { left == before, returned }, { true, 2 })
held = true
leave()
check("a debug session keeps it while detached", after(IDLE * 4), true)
held = false
come_back()

print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
