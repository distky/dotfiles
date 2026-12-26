-- The container panel: a floating window that shows one workspace's container
-- and refreshes itself while open. It only displays and asks; what to show comes
-- from `snapshot`, and what keys do from `actions` (see container/init.lua).
local M = {}

local REFRESH_MS = 2000
local ns = vim.api.nvim_create_namespace("distky_container_panel")

-- Options whose value is the next word, when looking for a java main class.
local TAKES_VALUE = {
	["-cp"] = true,
	["-classpath"] = true,
	["--class-path"] = true,
	["-p"] = true,
	["--module-path"] = true,
	["--add-modules"] = true,
	["--add-opens"] = true,
	["--add-exports"] = true,
}
local PLUMBING = { "podman%-init", "^sleep infinity", "^cat$", "/opt/jdtls/start", "/opt/spring/start", "/dev/tcp/" }

-- What a process is, in a few words; nil for the container's own plumbing.
function M.process_name(args)
	for _, pattern in ipairs(PLUMBING) do
		if args:find(pattern) then
			return nil
		end
	end
	if args:find("org.eclipse.jdt.ls.core", 1, true) then
		return "jdtls (language server)"
	elseif args:find("/opt/spring/server.jar", 1, true) then
		return "Spring Boot (language server)"
	elseif args:find("plexus.classworlds", 1, true) then
		return "Maven"
	elseif args:find("GradleDaemon", 1, true) or args:find("GradleWrapperMain", 1, true) then
		return "Gradle"
	end
	local words = vim.split(args, "%s+", { trimempty = true })
	if vim.fs.basename(words[1] or "") == "java" then
		local i = 2
		while words[i] do
			if words[i] == "-jar" then
				return vim.fs.basename(words[i + 1] or "java")
			elseif TAKES_VALUE[words[i]] then
				i = i + 1
			elseif not words[i]:find("^[-@]") then
				return words[i]:match("[^./]+$")
			end
			i = i + 1
		end
	end
	return #args > 50 and args:sub(1, 49) .. "…" or args
end

function M.age(seconds)
	if seconds < 60 then
		return seconds .. "s"
	elseif seconds < 3600 then
		return math.floor(seconds / 60) .. "m"
	end
	return string.format("%dh %dm", math.floor(seconds / 3600), math.floor(seconds % 3600 / 60))
end

-- Lines and their highlights ({ row, start column, end column, group }).
function M.render(info)
	local lines, marks = { "" }, {}
	local function add(label, text, group)
		local line = string.format("  %-11s%s", label, text)
		table.insert(lines, line)
		table.insert(marks, { #lines - 1, 2, 2 + #label, "Comment" })
		if group then
			table.insert(marks, { #lines - 1, #line - #text, #line, group })
		end
	end
	local function list(label, items, empty)
		for i, item in ipairs(#items > 0 and items or { empty }) do
			add(i == 1 and label or "", item, #items == 0 and "Comment" or nil)
		end
	end

	local c = info.container
	if info.busy then
		add("Status", info.busy, "DiagnosticWarn")
	elseif info.error then
		add("Status", (info.error:gsub("\n.*", "")), "DiagnosticError")
	elseif not c then
		add("Status", "○ not created", "Comment")
	elseif not c.running then
		add("Status", "○ stopped", "Comment")
	else
		add("Status", "● running for " .. M.age(math.max(0, os.time() - c.started)), "DiagnosticOk")
	end
	if info.outdated then
		add("", "folders, ports, network or image changed: r applies it", "DiagnosticWarn")
	end
	if c and c.running then
		add("Memory", c.memory or "?")
		add("CPU", c.cpu or "?")
	end
	add(
		"jdtls",
		info.connected and "connected to this Neovim" or "not connected",
		not info.connected and "Comment" or nil
	)
	if c and c.running then
		add("Used by", info.others == 0 and "this Neovim" or string.format("this Neovim and %d more", info.others))
	end
	table.insert(lines, "")

	add("Network", info.offline and "off, cached dependencies only" or "on")
	list(
		"Ports",
		vim.tbl_map(function(port)
			local host, inner = port:match("^(%d+):(%d+)$")
			return string.format("localhost:%s → %s", host, inner)
		end, info.offline and {} or info.ports),
		info.offline and "none while offline" or "none published"
	)
	list(
		"Folders",
		vim.tbl_map(function(folder)
			return vim.fn.fnamemodify(folder, ":~")
		end, info.folders),
		""
	)
	if c and c.running then
		local processes = {}
		for _, process in ipairs(c.processes or {}) do
			local name = M.process_name(process.args)
			if name then
				table.insert(processes, string.format("%-32s %5d MB  %s", name, process.memory_mb, process.age))
			end
		end
		list("Running", processes, "nothing")
	end
	table.insert(lines, "")
	add("Container", info.id)
	add("Image", c and c.image or "-")
	table.insert(lines, "")
	table.insert(lines, "  s start/stop   r restart   t terminal   p port   n network   o open in browser   q close")
	table.insert(marks, { #lines - 1, 0, #lines[#lines], "Comment" })
	return lines, marks
end

-- snapshot(cb) calls back with the info render() takes. actions: key -> { run, busy },
-- where run(done, close) calls done to refresh, and busy is shown until it does.
function M.open(title, snapshot, actions)
	local buf = vim.api.nvim_create_buf(false, true)
	vim.bo[buf].bufhidden = "wipe"
	vim.bo[buf].filetype = "distky_container"
	local win = vim.api.nvim_open_win(buf, true, {
		relative = "editor",
		style = "minimal",
		border = "rounded",
		title = " " .. title .. " ",
		title_pos = "center",
		width = 1,
		height = 1,
		row = 0,
		col = 0,
	})
	vim.wo[win].wrap = true
	vim.wo[win].breakindentopt = "shift:11" -- under the values, past the labels

	local busy, last
	local function open()
		return vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_win_is_valid(win)
	end
	local function close()
		if vim.api.nvim_win_is_valid(win) then
			vim.api.nvim_win_close(win, true)
		end
	end
	local function draw(info)
		last = info
		info.busy = busy
		local lines, marks = M.render(info)
		local width = 0
		for _, line in ipairs(lines) do
			width = math.max(width, vim.api.nvim_strwidth(line) + 2)
		end
		width = math.min(width, vim.o.columns - 4)
		vim.bo[buf].modifiable = true
		vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
		vim.bo[buf].modifiable = false
		vim.api.nvim_win_set_width(win, width)
		local rows = vim.api.nvim_win_text_height(win, {}).all -- counts wrapped lines
		local height = math.min(rows, vim.o.lines - 4)
		vim.api.nvim_win_set_config(win, {
			relative = "editor",
			width = width,
			height = height,
			row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1),
			col = math.floor((vim.o.columns - width) / 2),
		})
		vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
		for _, mark in ipairs(marks) do
			vim.api.nvim_buf_set_extmark(buf, ns, mark[1], mark[2], { end_col = mark[3], hl_group = mark[4] })
		end
	end

	local function refresh(again)
		snapshot(function(info)
			if not open() then
				return
			end
			draw(info)
			if again then
				vim.defer_fn(function()
					if open() then
						refresh(true)
					end
				end, REFRESH_MS)
			end
		end)
	end

	local function map(key, fn)
		vim.keymap.set("n", key, fn, { buffer = buf, nowait = true, silent = true })
	end
	map("q", close)
	map("<Esc>", close)
	for key, action in pairs(actions) do
		map(key, function()
			if busy then
				return
			end
			busy = action.busy
			if busy and last then
				draw(last)
			end
			-- Deferred, so the line above is on screen before run blocks.
			vim.defer_fn(function()
				action.run(function()
					busy = nil
					if open() then
						refresh()
					end
				end, close)
			end, busy and 20 or 0)
		end)
	end
	refresh(true)
	return win
end

return M
