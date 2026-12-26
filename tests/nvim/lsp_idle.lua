-- Stopping idle language servers (lua/distky/lsp_idle.lua), with an in-process server.
-- Run from the repo root:  nvim --headless -l tests/nvim/lsp_idle.lua
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
-- The runtimepath loader runs before package.path, so put the source tree first
-- or require() finds the deployed ~/.config/nvim copy instead.
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. package.path

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = got == want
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

print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
