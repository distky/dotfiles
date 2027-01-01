-- Java containers: Neovim runs on the host, everything that needs a JDK runs in
-- a hardened container (dot_config/nvim/container/Containerfile), one per
-- workspace. Callers need four functions:
--
--   workspace(path)            the workspace a file belongs to, or nil
--   start(ws, cb)              make sure its container runs; cb(ok, error)
--   command(ws, argv, opts)    the host command that runs argv inside it
--   connect(ws, port)          the host command whose stdio is a port inside it
--
-- Folders are mounted at their host paths, so a path means the same on both
-- sides. A process inside can't see host process ids: anything that watches its
-- parent (language servers and their `processId`) must not be given Neovim's.
--
-- Not covered by the lockdown: code in the container can change the mounted
-- folders, including .git/config and .git/hooks, which the host's git obeys.
local workspaces = require("distky.container.workspaces")
local server = require("distky.container.server")
local idle = require("distky.lsp.idle")
local terminal = require("distky.container.terminal")

local MEMORY = "6g"

local M = {
	runtime = require("distky.container.podman"),
	lease_dir = vim.fs.joinpath(vim.fn.stdpath("state"), "containers"),
	image_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "container"),
}

M.workspace = workspaces.resolve

local waiting = {} -- workspace id -> callbacks of a start in progress
local skipped = {} -- workspace id -> true when the question was dismissed
local ready = {} -- workspace id -> the workspace, once started by this Neovim
local resting = {} -- workspace id -> the workspace, while given up by a detached session

local function notify(message, level)
	vim.notify(message, level or vim.log.levels.INFO, { title = "Java container" })
end

-- Call an async function from a coroutine and return what it calls back with.
local function await(fn, ...)
	local co = coroutine.running()
	local args, result, yielded = { ... }, nil, false
	table.insert(args, function(...)
		result = vim.F.pack_len(...)
		if yielded then
			coroutine.resume(co)
		end
	end)
	fn(unpack(args))
	if not result then
		yielded = true
		coroutine.yield()
	end
	return vim.F.unpack_len(assert(result))
end

-- Leases: one file per Neovim using a container, named after its process id, so
-- the last one out can stop it. A crashed Neovim's lease counts for nothing.
local function lease_path(id, pid)
	return vim.fs.joinpath(M.lease_dir, id, tostring(pid or vim.uv.os_getpid()))
end

local function take_lease(id)
	vim.fn.mkdir(vim.fs.joinpath(M.lease_dir, id), "p")
	assert(io.open(lease_path(id), "w")):close()
end

-- How many other running Neovims use the container.
local function count_others(id)
	local others = 0
	for name in vim.fs.dir(vim.fs.joinpath(M.lease_dir, id)) do
		local pid = tonumber(name)
		if pid and pid ~= vim.uv.os_getpid() then
			if vim.uv.kill(pid, 0) == 0 then
				others = others + 1
			else
				vim.uv.fs_unlink(lease_path(id, pid))
			end
		end
	end
	return others
end

local function used_by_others(id)
	return count_others(id) > 0
end

local function release(id)
	ready[id] = nil
	vim.uv.fs_unlink(lease_path(id))
end

-- The image is named after its Containerfile's contents, so editing that file
-- builds a new image and recreates containers on their next start.
local function image_name()
	local file = assert(io.open(vim.fs.joinpath(M.image_dir, "Containerfile")))
	local text = file:read("*a")
	file:close()
	return "localhost/nvim-java:" .. vim.fn.sha256(text):sub(1, 12)
end

local function container_spec(ws)
	local spec = {
		id = ws.id,
		image = image_name(),
		folders = ws.folders,
		ports = ws.ports,
		offline = ws.offline,
		memory = MEMORY,
		selinux = vim.uv.fs_stat("/sys/fs/selinux/enforce") ~= nil,
	}
	-- Mounts and ports are fixed at creation: a new hash means a new container.
	spec.config = vim.fn.sha256(table.concat(M.runtime.run_args(vim.tbl_extend("force", spec, { config = "" })), "\n"))
	return spec
end

local function bring_up(ws)
	if ws.allowed == nil and not skipped[ws.id] then
		local choice = await(vim.ui.select, { "Yes", "No" }, {
			prompt = string.format("Run Java for %s in a container? It can edit %s", ws.name, ws.root),
		})
		if choice then
			ws = assert(workspaces.allow(ws, choice == "Yes"))
		else
			skipped[ws.id] = true
		end
	end
	if not ws.allowed then
		return false, string.format("%s is not allowed to run a container; :Container add allows it", ws.name)
	end

	take_lease(ws.id)
	local runtime, spec = M.runtime, container_spec(ws)

	local ok, result = await(runtime.image_exists, spec.image)
	if ok and not result then
		notify("Building the Java image. The first time takes a few minutes.")
		ok, result = await(runtime.build, spec.image, M.image_dir)
	end
	if not ok then
		return false, result
	end

	local current
	ok, current = await(runtime.inspect, ws.id)
	if not ok then
		return false, current
	end
	if current and current.config ~= spec.config then
		if current.running and used_by_others(ws.id) then
			notify(
				ws.name
					.. "'s settings changed, but another Neovim is using its container. They apply after both close.",
				vim.log.levels.WARN
			)
			return true
		end
		ok, result = await(runtime.remove, ws.id)
		if not ok then
			return false, result
		end
		current = nil
	end
	if not current then
		return await(runtime.create, spec)
	elseif not current.running then
		return await(runtime.start, ws.id)
	end
	return true
end

-- Make sure the workspace's container runs, asking first if it never has.
-- Calls made while one is in progress share its result.
function M.start(ws, cb)
	cb = cb or function() end
	if waiting[ws.id] then
		table.insert(waiting[ws.id], cb)
		return
	end
	waiting[ws.id] = { cb }
	coroutine.wrap(function()
		local called, ok, err = xpcall(bring_up, debug.traceback, ws)
		if not called then
			ok, err = false, ok
		end
		if ok then
			ready[ws.id], resting[ws.id] = ws, nil
		elseif not ready[ws.id] then -- a failed recheck keeps the lease on a running container
			release(ws.id)
		end
		local callbacks = waiting[ws.id]
		waiting[ws.id] = nil
		for _, callback in ipairs(callbacks) do
			callback(ok, not ok and err or nil)
		end
	end)()
end

-- The host command that runs `argv` in the workspace's container, which must be
-- started. opts.cwd defaults to the workspace's first folder; opts.tty is for
-- commands shown in a terminal.
function M.command(ws, argv, opts)
	opts = opts or {}
	return M.runtime.exec_argv(ws.id, argv, { cwd = opts.cwd or ws.root, tty = opts.tty })
end

-- The host command whose stdin and stdout are a TCP connection to `port` on the
-- container's own loopback, so nothing has to be published to reach it.
function M.connect(ws, port)
	local script = "exec 3<>/dev/tcp/127.0.0.1/$1; cat <&3 & cat >&3; kill $!"
	return M.command(ws, { "bash", "-c", script, "connect", tostring(port) })
end

-- Stop the container unless another Neovim is using it.
function M.stop(ws, cb)
	cb = cb or function() end
	if used_by_others(ws.id) then
		return cb(false, "another Neovim is using " .. ws.name .. "'s container")
	end
	server.detach(ws)
	release(ws.id)
	M.runtime.stop(ws.id, cb)
end

-- Start after a stop: also reconnects the files that lost their language server.
local function start_again(ws, cb)
	skipped[ws.id] = nil
	M.start(ws, function(ok, err)
		if ok then
			server.attach(ws)
		end
		cb(ok, err)
	end)
end

local function restart(ws, cb)
	M.stop(ws, function(ok, err)
		if not ok then
			return cb(false, err)
		end
		start_again(ws, cb)
	end)
end

-- Give up every container this Neovim holds, stopping those nobody else uses.
function M.release_all()
	for id in vim.fs.dir(M.lease_dir) do
		if vim.uv.fs_stat(lease_path(id)) then
			release(id)
			if not used_by_others(id) then
				M.runtime.stop_detached(id)
			end
		end
	end
end

-- Whether something of this Neovim still works in the container: a debug session,
-- or a command in a terminal, such as a running app.
local function in_use(ws)
	for _, client in ipairs(server.clients(ws)) do
		if idle.held(client) then
			return true
		end
	end
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.b[buf].distky_container == ws.id and vim.fn.jobwait({ vim.bo[buf].channel }, 0)[1] == -1 then
			return true
		end
	end
	return false
end

-- Nobody has been attached to this live session for a while: give up its
-- containers. Coming back reconnects their files, which starts them again.
function M.rest()
	for id, ws in pairs(ready) do
		if not waiting[id] and not in_use(ws) then
			server.detach(ws)
			release(id)
			resting[id] = ws
			if not used_by_others(id) then
				M.runtime.stop(id, function(ok, err)
					if not ok then
						notify(err, vim.log.levels.ERROR)
					end
				end)
			end
		end
	end
end

function M.resume()
	local again = resting
	resting = {}
	for _, ws in pairs(again) do
		server.attach(ws)
	end
end

local function report(done)
	return function(ok, err)
		if ok then
			notify(done)
		else
			notify(err, vim.log.levels.ERROR)
		end
	end
end

-- The project a file belongs to, inside the workspace: where its commands run.
function M.project_dir(ws, path)
	local dir = vim.fs.root(path, { "mvnw", "gradlew", "pom.xml", "build.gradle", "build.gradle.kts" })
	dir = dir and vim.uv.fs_realpath(dir)
	for _, folder in ipairs(ws.folders) do
		if dir and (dir == folder or vim.startswith(dir, folder .. "/")) then
			return dir
		end
	end
	return ws.root
end

-- Start the container, then call open(command) with the host command for argv.
local function in_container(ws, path, argv, open)
	M.start(ws, function(ok, err)
		if not ok then
			return notify(err, vim.log.levels.ERROR)
		end
		open(M.command(ws, argv, { cwd = M.project_dir(ws, path), tty = true }))
	end)
end

local function toggle_shell(ws, path)
	if not terminal.toggle_shell(ws) then
		in_container(ws, path, { "bash" }, function(command)
			terminal.open_shell(ws, command)
		end)
	end
end

-- The workspace of an open panel. Something else can have forgotten it meanwhile.
local function panel_workspace(root)
	return assert(M.workspace(root), root .. " is no longer a workspace")
end

local RESTART_HINT = "; :Container restart applies it"

-- What the panel shows about a workspace's container.
local function snapshot(root, cb)
	local ws = panel_workspace(root)
	M.runtime.details(ws.id, function(ok, details)
		cb({
			id = ws.id,
			folders = ws.folders,
			ports = ws.ports,
			offline = ws.offline,
			error = not ok and details or nil,
			container = ok and details or nil,
			outdated = ok and details ~= nil and details.config ~= container_spec(ws).config,
			connected = #server.clients(ws) > 0,
			others = count_others(ws.id),
		})
	end)
end

local function open_panel(opened, path)
	local root = opened.root
	-- Settings can change while the panel is open, so every key looks them up.
	local function finish(message, done)
		local tell = report(message)
		return function(ok, err)
			tell(ok, err)
			done()
		end
	end
	require("distky.container.panel").open(opened.name, function(cb)
		snapshot(root, cb)
	end, {
		s = {
			busy = "working…",
			run = function(done)
				local ws = panel_workspace(root)
				M.runtime.inspect(ws.id, function(ok, current)
					if ok and current and current.running then
						M.stop(ws, finish(ws.name .. "'s container is stopped", done))
					else
						start_again(ws, finish(ws.name .. "'s container is running", done))
					end
				end)
			end,
		},
		r = {
			busy = "restarting…",
			run = function(done)
				local ws = panel_workspace(root)
				restart(ws, finish(ws.name .. "'s container restarted", done))
			end,
		},
		t = {
			run = function(_, close)
				close()
				toggle_shell(panel_workspace(root), path)
			end,
		},
		p = {
			run = function(done)
				vim.ui.input({ prompt = "Publish or unpublish port (8080 or 9090:8080): " }, function(text)
					if text and text ~= "" then
						local changed, err = workspaces.toggle_port(panel_workspace(root), text)
						if not changed then
							notify(err, vim.log.levels.ERROR)
						end
					end
					done()
				end)
			end,
		},
		n = {
			run = function(done)
				workspaces.toggle_offline(panel_workspace(root))
				done()
			end,
		},
		o = {
			run = function()
				local ws = panel_workspace(root)
				if ws.offline then
					return notify("Offline: no port is published; n turns the network on", vim.log.levels.WARN)
				end
				local port = ws.ports[1]
				if not port then
					return notify("No port is published yet; p publishes one", vim.log.levels.WARN)
				end
				vim.ui.open("http://localhost:" .. port:match("^%d+"))
			end,
		},
	})
end

-- name -> function(ws, path, args)
local commands = {
	add = function(_, path, args)
		local ws, err = workspaces.add(args[1] or path)
		if not ws then
			return notify(err, vim.log.levels.ERROR)
		end
		skipped[ws.id] = nil
		notify(ws.root .. " is now a workspace")
		M.start(ws, report(ws.name .. "'s container is running"))
	end,
	join = function(ws, _, args)
		if not args[1] then
			return notify("Usage: :Container join <folder>", vim.log.levels.ERROR)
		end
		local joined, err = workspaces.join(ws, args[1])
		report(string.format("Added %s to %s%s", args[1], ws.name, RESTART_HINT))(joined, err)
	end,
	remove = function(ws, _, args)
		if args[1] then
			local left, err = workspaces.leave(ws, args[1])
			return report(string.format("Removed %s from %s%s", args[1], ws.name, RESTART_HINT))(left, err)
		end
		local question = string.format("Delete %s's container and its Maven and Gradle caches?", ws.name)
		if vim.fn.confirm(question, "&Yes\n&No", 2) ~= 1 then
			return
		end
		M.stop(ws, function(ok, err)
			if not ok then
				return notify(err, vim.log.levels.ERROR)
			end
			M.runtime.remove(ws.id, function(removed, remove_err)
				if not removed then
					return notify(remove_err, vim.log.levels.ERROR)
				end
				workspaces.forget(ws)
				M.runtime.remove_volume(
					ws.id,
					report(ws.name .. " is no longer a workspace. Your files are untouched.")
				)
			end)
		end)
	end,
	port = function(ws, _, args)
		local changed, err = workspaces.toggle_port(ws, args[1] or "")
		local ports = changed and table.concat(changed.ports, ", ") or ""
		report("Published ports: " .. (ports == "" and "none" or ports) .. RESTART_HINT)(changed, err)
	end,
	offline = function(ws)
		local changed, err = workspaces.toggle_offline(ws)
		local state = changed and changed.offline and "off; only cached dependencies work" or "on"
		report(string.format("Network of %s: %s%s", ws.name, state, RESTART_HINT))(changed, err)
	end,
	start = function(ws)
		start_again(ws, report(ws.name .. "'s container is running"))
	end,
	stop = function(ws)
		M.stop(ws, report(ws.name .. "'s container is stopped"))
	end,
	restart = function(ws)
		restart(ws, report(ws.name .. "'s container restarted"))
	end,
	shell = function(ws, path)
		toggle_shell(ws, path)
	end,
	run = function(ws, path, args)
		if #args == 0 then
			return notify("Usage: :Container run <command>", vim.log.levels.ERROR)
		end
		in_container(ws, path, args, function(command)
			terminal.run(ws, table.concat(args, " "), command)
		end)
	end,
	status = function(ws, path)
		open_panel(ws, path)
	end,
}

function M.setup()
	local hinted = false
	local group = vim.api.nvim_create_augroup("distky_container", { clear = true })

	vim.api.nvim_create_autocmd("FileType", {
		group = group,
		callback = function(ev)
			local path = vim.api.nvim_buf_get_name(ev.buf)
			if vim.bo[ev.buf].buftype ~= "" or not vim.startswith(path, "/") or not server.takes(ev.buf) then
				return
			end
			local ws = M.workspace(path)
			if not ws then
				-- a config file alone doesn't say that this is a Java project
				if not hinted and vim.bo[ev.buf].filetype == "java" and not require("distky.scratch").owns(path) then
					hinted = true
					notify(
						"This Java file is in no workspace. :Container add <folder> runs its project in a container."
					)
				end
				return
			end
			if ready[ws.id] or skipped[ws.id] or ws.allowed == false then
				return
			end
			M.start(ws, function(ok, err)
				if not ok and M.workspace(path).allowed then
					notify(err, vim.log.levels.ERROR)
				end
			end)
		end,
	})

	-- Save workspace files in place. By default Neovim swaps in a new file, and on
	-- macOS the container briefly finds nothing at that path (jdtls then fails
	-- with "Could not read file"). BufWritePre is too late to change this.
	vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile", "BufFilePost" }, {
		group = group,
		callback = function(ev)
			local path = vim.api.nvim_buf_get_name(ev.buf)
			local ok, ws = pcall(M.workspace, path)
			if vim.startswith(path, "/") and ok and ws then
				vim.bo[ev.buf].backupcopy = "yes"
			end
		end,
	})

	vim.api.nvim_create_autocmd("VimLeavePre", { group = group, callback = M.release_all })
	idle.while_detached(M.rest, M.resume)

	vim.keymap.set("n", "<leader>cp", "<cmd>Container<CR>", { desc = "Container panel" })
	vim.keymap.set("n", "<leader>ct", "<cmd>Container shell<CR>", { desc = "Container terminal: open, focus or hide" })
	vim.api.nvim_create_user_command("Container", function(opts)
		local args = vim.list_slice(opts.fargs, 2)
		local name = opts.fargs[1] or "status"
		if not commands[name] then
			return notify("Unknown :Container command " .. name, vim.log.levels.ERROR)
		end
		local path = vim.api.nvim_buf_get_name(0)
		if vim.bo.buftype ~= "" or path == "" then
			path = vim.b.distky_container_root or vim.fn.getcwd() -- a container's terminal knows its own
		end
		local ws = M.workspace(path)
		if name == "add" then
			path = vim.fn.isdirectory(path) == 1 and path
				or vim.fs.root(path, { ".git", "mvnw", "gradlew" })
				or vim.fs.dirname(path)
		elseif not ws then
			return notify("Not in a workspace. :Container add <folder> makes one.", vim.log.levels.ERROR)
		end
		commands[name](ws, path, args)
	end, {
		nargs = "*",
		desc = "Java container for this workspace",
		complete = function(lead, line)
			if line:match("^%s*%S+%s+%S*$") then
				local names = vim.tbl_filter(function(name)
					return vim.startswith(name, lead)
				end, vim.tbl_keys(commands))
				table.sort(names)
				return names
			end
			return vim.fn.getcompletion(lead, "dir")
		end,
	})
end

return M
