-- Live sessions: Neovims you chose to keep, which run on when you leave them (see
-- GLOSSARY.md). Neovim does the moving, with :connect and :detach; this module
-- knows which Neovims are live sessions, and makes sure leaving loses nothing.
--
-- Each has two files in M.dir, named after its folder: a record (.json) and its
-- socket (.sock). The record is what allows only one per folder. The socket is our
-- own because Neovim's default one is in the temporary folder, which macOS cleans
-- while a session may be left for days.
local panel = require("distky.ui.panel")
local unsaved = require("distky.unsaved")

local ANSWER_MS = 500 -- a session waiting at a prompt never answers
local RESTART_S = 30 -- how long :restart may take before its session counts as gone

local M = { dir = vim.fs.joinpath(vim.fn.stdpath("state"), "live-sessions") }

local current -- this Neovim's record, once it is a live session

local function notify(message, level)
	vim.notify(message, level or vim.log.levels.INFO, { title = "Live sessions" })
end

local function here()
	local cwd = vim.fn.getcwd(-1, -1)
	return vim.uv.fs_realpath(cwd) or cwd
end

local function base(folder)
	return vim.fs.joinpath(M.dir, vim.fn.sha256(folder):sub(1, 12))
end

local function record_text(record)
	return vim.json.encode({
		folder = record.folder,
		pid = record.pid,
		server = record.server,
		restarting = record.restarting,
	})
end

local function write(path, text)
	local file = assert(io.open(path, "w"))
	file:write(text)
	file:close()
end

local function forget(folder)
	vim.uv.fs_unlink(base(folder) .. ".json")
	vim.uv.fs_unlink(base(folder) .. ".sock")
end

-- The record at `path`, or nil. One left by a crash is cleaned up.
local function read(path)
	local file = io.open(path)
	if not file then
		return nil
	end
	local text = file:read("*a")
	file:close()
	local ok, record = pcall(vim.json.decode, text)
	if not ok or type(record) ~= "table" or not record.folder or not record.pid then
		return nil
	end
	local restarting = record.restarting and os.time() - record.restarting < RESTART_S
	if not restarting and vim.uv.kill(record.pid, 0) ~= 0 then
		forget(record.folder)
		return nil
	end
	record.name = vim.fs.basename(record.folder)
	record.addr = base(record.folder) .. ".sock"
	record.current = record.pid == vim.uv.os_getpid()
	return record
end

local function find(folder)
	return read(base(folder) .. ".json")
end

local function list()
	local sessions = {}
	for file in vim.fs.dir(M.dir) do
		local session = file:match("%.json$") and read(vim.fs.joinpath(M.dir, file))
		if session then
			table.insert(sessions, session)
		end
	end
	return sessions
end

-- Run Lua in another session: cb(reached, answered, result). Unlike rpcrequest()
-- this gives up on a session that waits at a prompt.
local function request(session, code, args, cb)
	local pipe = assert(vim.uv.new_pipe())
	local timer = assert(vim.uv.new_timer())
	local reached, out, done = false, "", false
	local finish = vim.schedule_wrap(function(answered, result)
		if done then
			return
		end
		done = true
		timer:close()
		pipe:close()
		cb(reached, answered, result)
	end)
	timer:start(ANSWER_MS, 0, function()
		finish(false)
	end)
	pipe:connect(session.addr, function(err)
		if err then
			return finish(false)
		end
		reached = true
		pipe:read_start(function(read_err, data)
			if read_err or not data then
				return finish(false)
			end
			out = out .. data
			-- [type, id, error, result]; fails to decode until all of it is here
			local ok, message = pcall(vim.mpack.decode, out)
			if ok then
				local fine = type(message) == "table" and message[3] == vim.NIL
				finish(fine, fine and message[4] or nil)
			end
		end)
		pipe:write(vim.mpack.encode({ 0, 0, "nvim_exec_lua", { code, args } }))
	end)
end

-- Asked by other sessions' panels.
function M.status()
	local status = unsaved.work()
	status.uis = #vim.api.nvim_list_uis()
	status.active = math.floor(vim.v.useractive / 1e9)
	return status
end

-- Also asked by other sessions. Returns why it can't stop, or nothing.
function M.quit(answer)
	if answer == "save" then
		local ok, err = unsaved.save_all()
		if not ok then
			return err
		end
	end
	-- After the answer is sent. What is left unsaved here, the user gave up.
	vim.defer_fn(function()
		vim.cmd("qall!")
	end, 20)
end

-- Whether this Neovim is a live session that nobody is looking at.
function M.detached()
	return current ~= nil and #vim.api.nvim_list_uis() == 0
end

-- Without this, Neovim stops when its terminal closes or connects elsewhere.
local function make_detachable()
	for _, ui in ipairs(vim.api.nvim_list_uis()) do
		vim.api.nvim_chan_set(ui.chan, { detach = true })
	end
end

-- Make this Neovim the live session of `folder`. Returns true, or false and why.
local function keep(folder)
	vim.fn.mkdir(M.dir, "p", "0o700")
	if find(folder) then
		return false, vim.fs.basename(folder) .. " already has a live session"
	end
	local record = { folder = folder, pid = vim.uv.os_getpid(), server = vim.v.servername }
	-- A link fails when the name exists, so two Neovims can't both get the folder.
	local path = base(folder) .. ".json"
	local draft = path .. "." .. record.pid
	write(draft, record_text(record))
	vim.uv.fs_unlink(base(folder) .. ".sock")
	local linked, err = vim.uv.fs_link(draft, path)
	vim.uv.fs_unlink(draft)
	if not linked then
		return false, err
	end
	local ok, start_err = pcall(vim.fn.serverstart, base(folder) .. ".sock")
	if not ok then
		forget(folder)
		return false, start_err
	end
	current = record
	make_detachable()
	return true
end

local function connect(session)
	request(session, "return true", {}, function(reached)
		if not reached then
			return notify(session.name .. " can't be reached", vim.log.levels.ERROR)
		end
		local ok, err = pcall(vim.cmd.connect, { session.addr, magic = { file = false } })
		if not ok then
			notify(tostring(err), vim.log.levels.ERROR)
		end
	end)
end

-- Switch to a session. Neovim stops one that isn't live when you leave it, so ask
-- first if that would lose anything.
local function switch(session)
	if session.current then
		return notify("You are in " .. session.name .. " already")
	elseif session.server == vim.env.NVIM then
		return notify("This Neovim runs in a terminal of " .. session.name, vim.log.levels.WARN)
	end
	local work = unsaved.work()
	local found = unsaved.describe(work)
	if current or not found then
		return connect(session)
	end
	if find(here()) then -- the folder's live session is taken, so this can't be kept
		return unsaved.ask("This Neovim", work, "leave", function(answer)
			local ok, err = true, nil
			if answer == "save" then
				ok, err = unsaved.save_all()
			end
			if not ok then
				return notify("Not leaving: " .. err, vim.log.levels.ERROR)
			end
			connect(session)
		end)
	end
	local yes = "Keep it as a live session"
	vim.ui.select({ "Cancel", yes }, { prompt = "This Neovim has " .. found .. ":" }, function(choice)
		if choice ~= yes then
			return
		end
		local ok, err = keep(here())
		if not ok then
			return notify(err, vim.log.levels.ERROR)
		end
		connect(session)
	end)
end

-- Attach to the folder's live session, or make this Neovim the one.
function M.attach()
	if current then
		return notify("This is the live session " .. vim.fs.basename(current.folder))
	end
	local session = find(here())
	if session then
		return switch(session)
	end
	local ok, err = keep(here())
	if ok then
		notify(vim.fs.basename(current.folder) .. " is now a live session: <leader>wd leaves it running")
	else
		notify(err, vim.log.levels.ERROR)
	end
end

function M.detach()
	if not current then
		return notify("This Neovim is not a live session; <leader>wa makes it one", vim.log.levels.WARN)
	end
	vim.cmd.detach()
end

-- Stop a session, asking first if that loses anything. done() is called when it
-- has stopped, or won't.
local function stop(session, done)
	local function check(answered, status)
		if not answered then
			notify(session.name .. " isn't answering. Switch to it: it may wait at a prompt.", vim.log.levels.WARN)
			return done()
		end
		done() -- the question may stay open for long
		unsaved.ask(session.name, status, "stop it", function(answer)
			local function result(ok, err)
				if not ok or (err and err ~= vim.NIL) then
					notify(session.name .. " was not stopped" .. (ok and ": " .. err or ""), vim.log.levels.ERROR)
					return
				end
				vim.wait(2000, function()
					return vim.uv.kill(session.pid, 0) ~= 0
				end, 20)
				done()
			end
			if session.current then
				local err = M.quit(answer)
				if err then
					result(true, err)
				end
			else
				local code = "return require('distky.live_sessions').quit(...)"
				request(session, code, { answer }, function(_, ok, err)
					result(ok, err)
				end)
			end
		end)
	end
	if session.current then
		check(true, M.status())
	else
		request(session, "return require('distky.live_sessions').status()", {}, function(_, answered, status)
			check(answered, status)
		end)
	end
end

-- The sessions with their status, this one first, then the latest used.
function M.snapshot(cb)
	local sessions = list()
	local pending = #sessions
	local function finish()
		table.sort(sessions, function(a, b)
			if a.current ~= b.current then
				return a.current
			end
			local a_active, b_active = a.status and a.status.active or 0, b.status and b.status.active or 0
			if a_active ~= b_active then
				return a_active > b_active
			end
			return a.folder < b.folder
		end)
		cb({ sessions = sessions })
	end
	if pending == 0 then
		return finish()
	end
	for _, session in ipairs(sessions) do
		local function add(status)
			session.status = status
			pending = pending - 1
			if pending == 0 then
				finish()
			end
		end
		if session.current then
			add(M.status())
		else
			request(session, "return require('distky.live_sessions').status()", {}, function(_, answered, status)
				add(answered and status or nil)
			end)
		end
	end
end

-- What to show of each session, with the names and states padded into columns.
local function describe(info)
	local name_width, state_width = 0, 0
	local rows = {}
	for _, session in ipairs(info.sessions) do
		local status = session.status
		local row = { session = session, icon = "○", group = "Comment" }
		if session.current then
			row.icon, row.group, row.state = "●", "DiagnosticOk", "here"
			if status.uis > 1 then
				row.state = ("here, %d windows connected"):format(status.uis)
			end
		elseif not status then
			row.icon, row.group, row.state = "!", "DiagnosticWarn", "not answering"
		elseif status.uis > 0 then
			row.icon, row.group = "◐", "DiagnosticInfo"
			row.state = ("open in %d %s"):format(status.uis, status.uis == 1 and "window" or "windows")
		elseif status.active > 0 then
			row.state = "used " .. panel.age(math.max(0, os.time() - status.active)) .. " ago"
		else
			row.state = "detached"
		end
		row.work = status and unsaved.describe(status)
		row.state = row.state .. (row.work and ", " .. row.work or "")
		name_width = math.max(name_width, vim.api.nvim_strwidth(session.name))
		state_width = math.max(state_width, vim.api.nvim_strwidth(row.state))
		table.insert(rows, row)
	end
	local function pad(text, width)
		return text .. (" "):rep(width - vim.api.nvim_strwidth(text))
	end
	for _, row in ipairs(rows) do
		row.name = pad(row.session.name, name_width)
		row.padded_state = pad(row.state, state_width)
		row.folder = vim.fn.fnamemodify(row.session.folder, ":~")
	end
	return rows
end

function M.render(info)
	local lines, marks, items = { "" }, {}, {}
	local rows = describe(info)
	for _, row in ipairs(rows) do
		local start = "  " .. row.icon .. " " .. row.name .. "   "
		local state = row.padded_state .. "   "
		table.insert(lines, start .. state .. row.folder)
		items[#lines] = { id = row.session.folder, session = row.session }
		table.insert(marks, { #lines - 1, 2, 2 + #row.icon, row.group })
		if row.work then
			table.insert(marks, { #lines - 1, #start, #start + #row.state, "DiagnosticWarn" })
		end
		table.insert(marks, { #lines - 1, #start + #state, #lines[#lines], "Comment" })
	end
	if #rows == 0 then
		table.insert(lines, "  No live sessions yet. a keeps this Neovim as one.")
	end
	table.insert(lines, "")
	table.insert(
		lines,
		info.busy and "  " .. info.busy or "  ⏎ switch   a keep this one   d detach   x stop   q close"
	)
	table.insert(marks, { #lines - 1, 0, #lines[#lines], info.busy and "DiagnosticWarn" or "Comment" })
	return lines, marks, items
end

-- For the shell's picker (nvl in bling.sh): a line per session with its socket, name,
-- state and folder, separated by tabs. Leaves out the one whose terminal this runs
-- in, which can't be shown inside itself.
function M.shell_lines(info)
	local lines = {}
	for _, row in ipairs(describe(info)) do
		if row.session.server ~= vim.env.NVIM then
			local fields =
				{ row.session.addr, row.icon .. " " .. row.name, "  " .. row.padded_state, "  " .. row.folder }
			table.insert(lines, table.concat(fields, "\t"))
		end
	end
	return lines
end

function M.open()
	return panel.open({
		title = "Live sessions",
		filetype = "distky_live_sessions",
		indent = 4,
		snapshot = M.snapshot,
		render = M.render,
		actions = {
			["<CR>"] = {
				run = function(_, close, item)
					if item then
						close()
						switch(item.session)
					end
				end,
			},
			a = {
				run = function(done, close)
					if not current and find(here()) then
						close() -- it attaches, which may ask
					end
					M.attach()
					done()
				end,
			},
			d = {
				run = function(_, close)
					if current then
						close()
					end
					M.detach()
				end,
			},
			x = {
				busy = "stopping…",
				run = function(done, _, item)
					if not item then
						return done()
					end
					stop(item.session, done)
				end,
			},
		},
	})
end

-- :restart starts another process, which finds its session by the record that the
-- old one marked while leaving.
local function resume()
	if not vim.startswith(vim.v.startreason, "restart") then
		return
	end
	for _, session in ipairs(list()) do
		if session.restarting then
			forget(session.folder)
			return keep(session.folder)
		end
	end
end

-- Whether Neovim was opened on a project, not on a file such as a commit message.
local function opened_folder()
	return vim.fn.argc() == 0 or (
			vim.fn.argc() == 1 and vim.fn.isdirectory(vim.fn.argv(0) --[[@as string]]) == 1
		)
end

function M.setup()
	resume()
	local group = vim.api.nvim_create_augroup("distky_live_sessions", { clear = true })
	vim.api.nvim_create_autocmd("UIEnter", {
		group = group,
		callback = function()
			if current then
				make_detachable()
			end
		end,
	})
	vim.api.nvim_create_autocmd("UIEnter", {
		group = group,
		once = true,
		callback = vim.schedule_wrap(function()
			local session = not current and opened_folder() and find(here())
			if session and session.server ~= vim.env.NVIM then
				notify(session.name .. " has a live session: <leader>wa attaches to it")
			end
		end),
	})
	vim.api.nvim_create_autocmd("VimLeavePre", {
		group = group,
		callback = function()
			if not current then
				return
			end
			if vim.startswith(vim.v.exitreason, "restart") then
				current.restarting = os.time()
				write(base(current.folder) .. ".json", record_text(current))
			else
				forget(current.folder)
			end
		end,
	})
	vim.keymap.set("n", "<leader>wl", M.open, { desc = "List live sessions" })
	vim.keymap.set("n", "<leader>wa", M.attach, { desc = "Attach to the folder's live session, or make this one live" })
	vim.keymap.set("n", "<leader>wd", M.detach, { desc = "Detach: leave this live session running" })
end

return M
