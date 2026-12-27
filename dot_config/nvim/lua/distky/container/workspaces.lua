-- Which folders share a container. A workspace comes from a marker file at the
-- top of a folder, or from this host's registry (stdpath("data")), which the
-- :Container commands edit. The marker only says "this is a workspace": ports,
-- extra folders and consent live in the registry, so a cloned repo can't ask
-- for anything.
local M = { MARKER = ".nvim-container" }

M.path = vim.fs.joinpath(vim.fn.stdpath("data"), "containers.json")

-- entry = { folders = { root, extra... }, ports = { "8080:8080" }, allowed = boolean, offline = boolean }
local function read()
	local file = io.open(M.path)
	if not file then
		return {}
	end
	local text = file:read("*a")
	file:close()
	local ok, entries = pcall(vim.json.decode, text)
	if not ok or type(entries) ~= "table" then
		error("container workspaces: cannot read " .. M.path .. "; fix or delete it")
	end
	return entries
end

local function write(entries)
	vim.fn.mkdir(vim.fs.dirname(M.path), "p")
	local tmp = M.path .. "." .. vim.uv.os_getpid()
	local file = assert(io.open(tmp, "w"))
	file:write(#entries == 0 and "[]" or vim.json.encode(entries))
	file:close()
	assert(vim.uv.fs_rename(tmp, M.path))
end

-- The real path, or for a file not written yet, that of its nearest real parent.
local function real(path)
	path = vim.fs.abspath(path)
	while true do
		local found = vim.uv.fs_realpath(path)
		if found then
			return found
		end
		local parent = vim.fs.dirname(path)
		if parent == path then
			return path
		end
		path = parent
	end
end

local function contains(folder, path)
	return path == folder or vim.startswith(path, folder .. "/")
end

-- Whether a path is inside the workspace's folders once links are followed. Code
-- in the container picks these paths, so a `..` or a link to nowhere, which would
-- only lead outside when the file is written, counts as outside.
function M.covers(ws, path)
	if not vim.startswith(path, "/") or ("/" .. path .. "/"):find("/%.%./") or path:find("%z") then
		return false
	end
	local found = vim.uv.fs_realpath(path)
	while not found do
		if vim.uv.fs_lstat(path) or path == "/" then
			return false
		end
		path = vim.fs.dirname(path)
		found = vim.uv.fs_realpath(path)
	end
	return vim.iter(ws.folders):any(function(folder)
		return contains(folder, found)
	end)
end

-- Folders that hold the system or programs, on macOS and Linux.
local SYSTEM = {
	"/Applications",
	"/Library",
	"/System",
	"/bin",
	"/boot",
	"/dev",
	"/etc",
	"/home/linuxbrew",
	"/lib",
	"/lib64",
	"/nix",
	"/opt",
	"/proc",
	"/root",
	"/sbin",
	"/sys",
	"/usr",
	"/var/db",
	"/var/lib",
	"/var/log",
	"/var/root",
}
-- In home: these with all they hold, and these only as a whole.
local HOME_PRIVATE = { "Applications", "Library" }
local HOME_SHARED = { "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public", "Videos" }

-- Why `dir` must not be mounted into a container, or nil when it may be.
local function refusal(dir)
	local home = assert(vim.uv.os_homedir())
	home = vim.uv.fs_realpath(home) or home
	local real_dir = dir:gsub("^/private/", "/") -- where macOS keeps /etc and /var
	if dir == "/" or contains(dir, home) then
		return "it would expose your home folder"
	elseif contains(home, dir) and dir:sub(#home + 2, #home + 2) == "." then
		return "hidden folders in your home hold keys and settings"
	elseif contains(home, dir) then
		local inside = dir:sub(#home + 2)
		if vim.list_contains(HOME_PRIVATE, inside:match("^[^/]+")) then
			return "it holds keychains, browser data or programs"
		elseif vim.list_contains(HOME_SHARED, inside) then
			return "it holds more than one project; pick the project's own folder"
		end
	elseif not real_dir:find("^/[^/]+/") then
		return "it is a top-level folder of the system"
	else
		for _, system in ipairs(SYSTEM) do
			if contains(system, real_dir) then
				return "it belongs to the system"
			end
		end
	end
	if dir:find("[,:\n]") then
		return "container mounts can't handle a comma or colon in the path"
	end
end

local function folder_arg(dir)
	local path = vim.uv.fs_realpath(vim.fs.abspath(dir))
	if not path or vim.fn.isdirectory(path) == 0 then
		return nil, dir .. " is not a folder"
	end
	local why = refusal(path)
	if why then
		return nil, string.format("%s can't be a workspace folder: %s", path, why)
	end
	return path
end

local function index_of(entries, root)
	for i, entry in ipairs(entries) do
		if entry.folders[1] == root then
			return i
		end
	end
end

local function workspace(entry)
	local root = entry.folders[1]
	local name = vim.fs.basename(root)
	local slug = name:lower():gsub("[^a-z0-9]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")
	return {
		id = string.format("nvim-java-%s-%s", slug, vim.fn.sha256(root):sub(1, 8)),
		name = name,
		root = root,
		folders = entry.folders,
		ports = entry.ports or {},
		offline = entry.offline == true,
		allowed = entry.allowed, -- nil: found by its marker, never asked about
	}
end

-- The workspace a path belongs to, or nil. The nearest folder wins, whether a
-- marker or the registry names it.
function M.resolve(path)
	path = real(path)
	local best, depth = nil, -1
	for _, entry in ipairs(read()) do
		for _, folder in ipairs(entry.folders) do
			if contains(folder, path) and #folder > depth then
				best, depth = entry, #folder
			end
		end
	end
	local marked = vim.fs.root(path, M.MARKER)
	if marked and #marked > depth and not refusal(marked) then
		best = { folders = { marked } }
	end
	return best and workspace(best)
end

-- Change one workspace's registry entry, creating it if only a marker names it.
local function update(root, change)
	local entries = read()
	local i = index_of(entries, root)
	if not i then
		table.insert(entries, { folders = { root }, ports = {} })
		i = #entries
	end
	local err = change(entries[i])
	if err then
		return nil, err
	end
	write(entries)
	return workspace(entries[i])
end

-- Remember the answer to "may this workspace run a container?".
function M.allow(ws, allowed)
	return update(ws.root, function(entry)
		entry.allowed = allowed
	end)
end

-- Make a folder a workspace of its own.
function M.add(dir)
	local path, err = folder_arg(dir)
	if not path then
		return nil, err
	end
	return M.allow({ root = path }, true)
end

-- Add a folder from anywhere on the host to an existing workspace.
function M.join(ws, dir)
	local path, err = folder_arg(dir)
	if not path then
		return nil, err
	end
	return update(ws.root, function(entry)
		for _, folder in ipairs(entry.folders) do
			if contains(folder, path) or contains(path, folder) then
				return string.format("%s overlaps %s, which %s already has", path, folder, ws.name)
			end
		end
		table.insert(entry.folders, path)
		entry.allowed = true
	end)
end

-- Take a joined folder out again. The first folder is the workspace itself.
function M.leave(ws, dir)
	local path = real(dir)
	if path == ws.root then
		return nil, ":Container remove without a folder removes the whole workspace"
	end
	return update(ws.root, function(entry)
		for i, folder in ipairs(entry.folders) do
			if folder == path then
				table.remove(entry.folders, i)
				return
			end
		end
		return string.format("%s is not one of %s's folders", path, ws.name)
	end)
end

-- Drop a workspace from the registry. One with a marker is asked about again.
function M.forget(ws)
	write(vim.tbl_filter(function(entry)
		return entry.folders[1] ~= ws.root
	end, read()))
end

-- Cut the workspace's container off from the network, or connect it again.
function M.toggle_offline(ws)
	return update(ws.root, function(entry)
		entry.offline = not entry.offline or nil
	end)
end

-- "8080" or "9090:8080" (host:container) -> "host:container"
function M.parse_port(text)
	local host, inner = text:match("^(%d+):(%d+)$")
	host, inner = host or text:match("^%d+$"), inner or text:match("^%d+$")
	for _, port in ipairs({ host or "0", inner or "0" }) do
		if tonumber(port) < 1 or tonumber(port) > 65535 then
			return nil, string.format("%q is not a port; use 8080 or 9090:8080 (host:container)", text)
		end
	end
	return host .. ":" .. inner
end

-- Publish a container port on the host, or stop publishing it if it already is.
function M.toggle_port(ws, text)
	local port, err = M.parse_port(text)
	if not port then
		return nil, err
	end
	return update(ws.root, function(entry)
		entry.ports = entry.ports or {}
		for i, existing in ipairs(entry.ports) do
			if existing == port then
				table.remove(entry.ports, i)
				return
			end
		end
		table.insert(entry.ports, port)
	end)
end

return M
