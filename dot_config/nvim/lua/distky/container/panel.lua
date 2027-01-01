-- The container panel: what distky.ui.panel shows about one workspace's container.
-- What to show comes from `snapshot`, and what keys do from `actions` (see
-- container/init.lua).
local panel = require("distky.ui.panel")

local M = {}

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
		add("Status", "● running for " .. panel.age(math.max(0, os.time() - c.started)), "DiagnosticOk")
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

-- snapshot(cb) calls back with the info render() takes; actions as in distky.ui.panel.
function M.open(title, snapshot, actions)
	return panel.open({
		title = title,
		filetype = "distky_container",
		indent = 11, -- under the values, past the labels
		snapshot = snapshot,
		render = M.render,
		actions = actions,
	})
end

return M
