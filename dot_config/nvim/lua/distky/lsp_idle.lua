-- When the LSP layer stops language servers nobody is looking at.
local M = {}

-- How long a language server may run with none of its buffers on screen.
local IDLE_STOP_MS = 5 * 60 * 1000

local holds = {}
local left, returned = {}, {}

-- Keep servers running while `fn(client)` returns true, for work that needs a
-- server but shows none of its buffers, such as a debug session.
function M.hold(fn)
	table.insert(holds, fn)
end

function M.held(client)
	return vim.iter(holds):any(function(fn)
		return fn(client)
	end)
end

-- For what else can rest while nobody looks at a live session: `on_left` runs once
-- it has been detached for as long as an idle server gets, and again after each
-- such stretch, since something may have been held; `on_return` when you are back.
function M.while_detached(on_left, on_return)
	table.insert(left, on_left)
	table.insert(returned, on_return)
end

-- Attach a buffer's enabled servers again. vim.lsp.enable() attaches on
-- FileType; this reruns only its autocmd.
function M.reattach(buf)
	vim.api.nvim_buf_call(buf, function()
		pcall(vim.api.nvim_exec2, "doautocmd <nomodeline> nvim.lsp.enable FileType", {})
	end)
end

-- Stop a language server once none of its buffers has been in a window (of any
-- tab) for IDLE_STOP_MS; in a detached live session none counts as visible. A
-- visible buffer keeps its servers running however long the editor sits
-- untouched. Hidden buffers stay open, and showing one again, or attaching again,
-- starts the servers that were stopped for it. A server something holds (see
-- M.hold) is kept, and checked again after another IDLE_STOP_MS.
function M.setup(idle_stop_ms)
	idle_stop_ms = idle_stop_ms or IDLE_STOP_MS
	local live_sessions = require("distky.live_sessions")
	local timers = {} -- client id -> pending stop
	local stopped = {} -- buffer -> true when it lost a server to the idle stop

	local function visible(client)
		if live_sessions.detached() then
			return false
		end
		for buf in pairs(client.attached_buffers) do
			if #vim.fn.win_findbuf(buf) > 0 then
				return true
			end
		end
		return false
	end

	local function cancel(id)
		local timer = timers[id]
		timers[id] = nil
		if timer and not timer:is_closing() then
			timer:stop()
			timer:close()
		end
	end

	local stop

	local function arm(id)
		timers[id] = vim.defer_fn(function()
			stop(id)
		end, idle_stop_ms)
	end

	function stop(id)
		timers[id] = nil
		local client = vim.lsp.get_client_by_id(id)
		if not client or visible(client) then
			return
		end
		if M.held(client) then
			return arm(id)
		end
		for buf in pairs(client.attached_buffers) do
			stopped[buf] = true
		end
		client:stop()
	end

	-- Scheduled, because these events fire before the window or buffer is gone.
	local refresh = vim.schedule_wrap(function()
		for _, client in ipairs(vim.lsp.get_clients()) do
			local id = client.id
			if visible(client) then
				cancel(id)
			elseif not timers[id] then
				arm(id)
			end
		end
	end)

	local group = vim.api.nvim_create_augroup("distky_lsp_idle_stop", { clear = true })
	vim.api.nvim_create_autocmd({ "BufWinEnter", "BufWinLeave", "BufEnter", "WinClosed", "LspAttach", "LspDetach" }, {
		group = group,
		callback = function()
			refresh()
		end,
	})
	local function restart(buf)
		if not stopped[buf] then
			return
		end
		stopped[buf] = nil
		vim.schedule(function()
			if vim.api.nvim_buf_is_loaded(buf) then
				M.reattach(buf)
			end
		end)
	end
	vim.api.nvim_create_autocmd("BufWinEnter", {
		group = group,
		callback = function(ev)
			restart(ev.buf)
		end,
	})

	-- A live session that nobody is attached to.
	local rest -- pending on_left calls
	local function arm_rest()
		-- a little later than the servers, so that those have had time to stop
		rest = vim.defer_fn(function()
			rest = nil
			if live_sessions.detached() then
				for _, fn in ipairs(left) do
					fn()
				end
				arm_rest()
			end
		end, idle_stop_ms + math.min(idle_stop_ms, 2000))
	end
	vim.api.nvim_create_autocmd("UILeave", {
		group = group,
		callback = vim.schedule_wrap(function()
			if live_sessions.detached() then
				refresh()
				if not rest then
					arm_rest()
				end
			end
		end),
	})
	vim.api.nvim_create_autocmd("UIEnter", {
		group = group,
		callback = function()
			if rest then
				rest:stop()
				rest:close()
				rest = nil
			end
			refresh()
			for _, win in ipairs(vim.api.nvim_list_wins()) do
				restart(vim.api.nvim_win_get_buf(win))
			end
			for _, fn in ipairs(returned) do
				fn()
			end
		end,
	})
	vim.api.nvim_create_autocmd("BufWipeout", {
		group = group,
		callback = function(ev)
			stopped[ev.buf] = nil
		end,
	})
end

return M
