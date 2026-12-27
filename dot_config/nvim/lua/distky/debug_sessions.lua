-- Several programs debugged at once. nvim-dap tracks sessions, and one program
-- can have a few (js-debug opens a child for each process or page). This module
-- groups them into programs, and keeps one of them in focus: the one the debug
-- keys act on and the panel shows.
local M = {}

local output = require("distky.debug_output")

local function dap()
	return require("dap")
end

local function notify(message, level)
	vim.notify(message, level or vim.log.levels.INFO, { title = "Debug" })
end

local function root_of(session)
	while session.parent do
		session = session.parent
	end
	return session
end

-- The session of a program that keys should reach: the paused one, else the
-- newest child, because a js-debug parent only starts its children.
local function active(session)
	if session.stopped_thread_id then
		return session, true
	end
	local ids = vim.tbl_keys(session.children or {})
	table.sort(ids, function(a, b)
		return a > b
	end)
	local newest
	for _, id in ipairs(ids) do
		local found, paused = active(session.children[id])
		if paused then
			return found, true
		end
		newest = newest or found
	end
	return newest or session, false
end

local function title(config)
	if config.type == "pwa-chrome" and type(config.url) == "string" then
		return "Browser: " .. config.url:gsub("^https?://", "")
	end
	return config.name
end

-- Every program being debugged, oldest first:
-- { { name, root, session, paused, focused }, ... }
function M.programs()
	local roots = vim.tbl_values(dap().sessions())
	table.sort(roots, function(a, b)
		return a.id < b.id
	end)
	local current = dap().session()
	local focused = current and root_of(current)
	local programs, seen = {}, {}
	for _, root in ipairs(roots) do
		local session, paused = active(root)
		local name = title(root.config)
		seen[name] = (seen[name] or 0) + 1
		table.insert(programs, {
			name = seen[name] > 1 and string.format("%s #%d", name, seen[name]) or name,
			root = root,
			session = session,
			paused = paused,
			focused = focused == root,
		})
	end
	return programs
end

function M.focused()
	local programs = M.programs()
	for _, program in ipairs(programs) do
		if program.focused then
			return program
		end
	end
	return programs[1]
end

local function where(program)
	if not program.paused then
		return "running"
	end
	local frame = program.session.current_frame
	local source = frame and frame.source
	local file = source and vim.fs.basename(source.path or source.name or "")
	return file and string.format("paused at %s:%d", file, frame.line) or "paused"
end

-- Point the debug keys and panel at a program, and show where it is paused.
function M.focus(program)
	dap().set_session(program.session)
	output.show(program.session) -- the REPL may be on a program that ended
	if program.paused and program.session.current_frame then
		dap().focus_frame()
	end
end

local function choose(prompt, extra, on_choice)
	-- The focused program first, because pickers start on their first item.
	local items, others = {}, {}
	for _, program in ipairs(M.programs()) do
		table.insert(program.focused and items or others, program)
	end
	vim.list_extend(items, others)
	vim.list_extend(items, extra)
	vim.ui.select(items, {
		prompt = prompt,
		format_item = function(item)
			if not item.root then
				return item.name
			end
			return string.format("%s  (%s%s)", item.name, item.focused and "current, " or "", where(item))
		end,
	}, function(item)
		if item then
			on_choice(item)
		end
	end)
end

function M.start()
	dap().continue({ new = true })
end

function M.pick()
	if #M.programs() == 0 then
		return M.start()
	end
	local extra = {}
	for _, root in ipairs(output.ended()) do
		table.insert(extra, {
			name = title(root.config) .. "  (ended, show its output)",
			run = function()
				output.show(root)
			end,
		})
	end
	table.insert(extra, { name = "Start another…", run = M.start })
	choose("Debug session", extra, function(item)
		if item.run then
			item.run()
		else
			M.focus(item)
		end
	end)
end

-- Run an nvim-dap action on the focused program. When that one is running but
-- another is paused, only move there: acting on code not in view is confusing.
function M.on_paused(action)
	return function()
		local program = M.focused()
		if not program then
			return notify("Nothing is being debugged; <Space>bc starts", vim.log.levels.WARN)
		elseif program.paused then
			dap().set_session(program.session)
			return dap()[action]()
		end
		for _, other in ipairs(M.programs()) do
			if other.paused then
				M.focus(other)
				return notify(string.format("%s is running. Switched to %s", program.name, other.name))
			end
		end
		notify(program.name .. " is running, not paused", vim.log.levels.WARN)
	end
end

function M.continue()
	if #M.programs() == 0 then
		return M.start()
	end
	M.on_paused("continue")()
end

-- Children first: js-debug's parent doesn't answer while it still has any.
local function detach(session, on_done)
	local _, child = next(session.children or {})
	if child then
		return detach(child, function()
			session.children[child.id] = nil
			detach(session, on_done)
		end)
	end
	session:disconnect({ terminateDebuggee = false }, on_done)
end

local quitting = {} -- root session id -> true, for programs ended on purpose

-- For programs Neovim attached to but also started, like a test: functions given
-- the root session, returning true when they end its program themselves.
M.enders = {}

local function quit(program)
	quitting[program.root.id] = true
	for _, ends in pairs(M.enders) do
		if ends(program.root) then
			return
		end
	end
	-- A program that was running before only gets its debugger removed.
	if program.root.config.request == "attach" then
		return detach(program.root)
	end
	dap().set_session(program.session)
	dap().terminate({ hierarchy = true }) -- from the root down
end

-- Ends one program. Always asks, even when only one is left: pressing the key
-- again after quitting one of two must not take the other with it.
function M.quit()
	if #M.programs() == 0 then
		return notify("Nothing is being debugged")
	end
	choose("Quit one program", {}, quit)
end

function M.quit_all()
	local programs = M.programs()
	if #programs == 0 then
		return notify("Nothing is being debugged")
	end
	for _, program in ipairs(programs) do
		quit(program)
	end
end

local last_end -- { text, asked } of the program that ended last

-- Say which program ended, whether that was asked for, and what still runs:
-- in a notification, at the end of its output and in the panel's top bar.
local function report_end(root)
	local asked = quitting[root.id]
	quitting[root.id] = nil
	output.on_end(root)
	vim.schedule(function()
		local left = vim.tbl_map(function(program)
			return program.name
		end, M.programs())
		local text = title(root.config) .. (asked and " was quit" or " ended by itself")
		last_end = { text = text, asked = asked }
		output.note(root, string.format("── %s at %s ──", text, os.date("%H:%M:%S")))
		require("dap-view.options.winbar").set_winbar_opt()
		notify(
			text
				.. (#left > 0 and ". Still running: " .. table.concat(left, ", ") or "")
		)
	end)
end

-- For the status line: the program the keys act on, and how many others there are.
function M.status()
	if not package.loaded.dap then
		return ""
	end
	local program = M.focused()
	if not program then
		return ""
	end
	local others = #M.programs() - 1
	local name = program.name:gsub("%%", "%%%%")
	return string.format("%s %s%s", program.paused and "⏸" or "▶", name, others > 0 and " +" .. others or "")
end

-- One key for the panel: close it when this tab shows it, else open it and go
-- there. Closing from inside returns to the window the cursor came from.
local came_from
function M.panel()
	local view = require("dap-view")
	local state = require("dap-view.state")
	local here = vim.api.nvim_get_current_win()
	if vim.tbl_contains(vim.api.nvim_tabpage_list_wins(0), state.winnr) then
		local inside = here == state.winnr
		view.close()
		if inside and came_from and vim.api.nvim_win_is_valid(came_from) then
			vim.api.nvim_set_current_win(came_from)
		end
		return
	end
	came_from = here
	view.open() -- closes the one in another tab, if any
	vim.api.nvim_set_current_win(state.winnr)
end

-- For the panel's top bar: the program it shows, or how the last one ended.
function M.panel_title()
	local program = M.focused()
	local text, group = M.status(), "DiagnosticOk"
	if program then
		group = program.paused and "DiagnosticWarn" or group
	elseif last_end then
		text = "■ " .. last_end.text:gsub("%%", "%%%%")
		group = last_end.asked and "Comment" or "DiagnosticError"
	else
		return ""
	end
	-- %<: on a narrow screen cut this short, not the section names
	return string.format("%%<%%#%s#%s%%*", group, text)
end

function M.setup()
	output.setup()

	-- When a program ends, nvim-dap falls back to any root session. For js-debug
	-- that is a parent with nothing to show, so fall back to a program's own one.
	local set_session = dap().set_session
	---@diagnostic disable-next-line: duplicate-set-field -- wrapped on purpose
	dap().set_session = function(session)
		local program = not session and M.programs()[1]
		set_session(program and program.session or session)
	end

	dap().listeners.after.initialize.distky_sessions = function(session)
		if not session.parent then
			session.on_close.distky_sessions = report_end
		end
	end

	-- Another program pausing must not pull the cursor away from the one being
	-- stepped through: nvim-dap would move the cursor but not the keys.
	dap().listeners.before.event_stopped.distky_sessions = function(session, body)
		local program = M.focused()
		if program and program.paused and program.root ~= root_of(session) then
			body.preserveFocusHint = true
			for _, other in ipairs(M.programs()) do
				if other.root == root_of(session) then
					notify(other.name .. " paused too; <Space>bs switches to it")
				end
			end
		end
	end
end

return M
