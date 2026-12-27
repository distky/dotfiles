-- One REPL text per debugged program. nvim-dap has a single REPL buffer that
-- every program prints into and that each new session clears, so this module
-- keeps a log per program and puts one of them in that buffer at a time.
local M = {}

local logs = {} -- a program's root session -> its log: { root, text, ended }
local shown -- the log in the REPL buffer; its text is there, not in the log

local function repl()
	return require("dap.repl")
end

local function root_of(session)
	while session.parent do
		session = session.parent
	end
	return session
end

local function log_of(session)
	local root = root_of(session)
	logs[root] = logs[root] or { root = root, text = "" }
	return logs[root]
end

local function buffer()
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "dap-repl" then
			return buf
		end
	end
end

-- Everything above the prompt, which is the last line.
local function read()
	local buf = buffer()
	return buf and table.concat(vim.api.nvim_buf_get_lines(buf, 0, -2, false), "\n") or ""
end

-- Real clearing, kept because setup() disarms the one nvim-dap calls.
local clear

local function show(log)
	if shown == log then
		return
	end
	if shown then
		shown.text = read()
	end
	shown = log
	clear()
	if log.text ~= "" then
		repl().append(log.text, "$", { newline = false })
		log.text = ""
	end
	local buf = buffer()
	for _, win in ipairs(buf and vim.fn.win_findbuf(buf) or {}) do
		vim.api.nvim_win_set_cursor(win, { vim.api.nvim_buf_line_count(buf), 0 })
	end
end

-- Put a program's output in the REPL, also after it ended.
function M.show(session)
	show(log_of(session))
end

function M.append(session, text)
	local log = log_of(session)
	if log == shown then
		repl().append(text, "$", { newline = false })
	else
		log.text = log.text .. text:gsub("\r\n", "\n")
	end
end

-- Programs that ended but whose output can still be read, oldest first.
function M.ended()
	local roots = {}
	for root, log in pairs(logs) do
		if log.ended then
			table.insert(roots, root)
		end
	end
	table.sort(roots, function(a, b)
		return a.id < b.id
	end)
	return roots
end

function M.on_end(root)
	log_of(root).ended = true
end

-- A line of our own in a program's output, never glued to what it printed last.
function M.note(session, text)
	local log = log_of(session)
	local before = log == shown and read() or log.text
	local newline = (before == "" or before:sub(-1) == "\n") and "" or "\n"
	M.append(session, newline .. text .. "\n")
end

-- Running a program again replaces what its previous run printed.
local function forget_previous(root)
	for other, log in pairs(logs) do
		if log.ended and other ~= root and other.config.name == root.config.name then
			logs[other] = nil
		end
	end
end

function M.setup()
	local dap = require("dap")

	-- nvim-dap clears the REPL whenever a session starts, even a js-debug child
	-- of the program on show. Only the `.clear` command should do that.
	clear = repl().clear
	---@diagnostic disable-next-line: duplicate-set-field -- replaced on purpose
	repl().clear = function() end
	repl().commands.clear = {}
	repl().commands.custom_commands[".clear"] = function()
		clear()
	end

	dap.defaults.fallback.on_output = function(session, body)
		if body.category ~= "telemetry" then
			M.append(session, body.output)
		end
	end

	dap.listeners.on_session.distky_output = function(_, session)
		if not session then
			return -- the last program ended: leave its output readable
		end
		if not session.parent then
			forget_previous(session)
		end
		M.show(session)

		-- The panel only re-evaluates watches for a paused program, so a running
		-- one would show the values of the program before it.
		if session.initialized and not session.stopped_thread_id then
			require("dap-view.refresher").refresh_all_expressions()
		end
	end
end

return M
