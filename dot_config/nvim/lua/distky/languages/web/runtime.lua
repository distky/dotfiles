-- Which runtime a package.json script ends up on. `bun run dev` often means
-- Node: bun hands a tool to the runtime its shebang names unless told --bun.
local M = {}

local LOCKFILES = {
	{ "bun.lock", "bun" },
	{ "bun.lockb", "bun" },
	{ "pnpm-lock.yaml", "pnpm" },
	{ "yarn.lock", "yarn" },
	{ "package-lock.json", "npm" },
}

local function read(path)
	local file = io.open(path)
	if not file then
		return nil
	end
	local text = file:read("*a")
	file:close()
	return text
end

-- The package manager that runs this package's scripts, from the nearest lockfile.
function M.runner(dir)
	for parent in vim.iter({ { dir }, vim.iter(vim.fs.parents(dir)):totable() }):flatten() do
		for _, entry in ipairs(LOCKFILES) do
			if vim.uv.fs_stat(vim.fs.joinpath(parent, entry[1])) then
				return entry[2]
			end
		end
	end
	return "npm"
end

-- [run] bun = true in bunfig.toml makes every script use bun.
local function always_bun(dir)
	local section
	for line in vim.gsplit(read(vim.fs.joinpath(dir, "bunfig.toml")) or "", "\n") do
		section = line:match("^%s*%[([^%]]+)%]") or section
		if section == "run" and line:match("^%s*bun%s*=%s*true") then
			return true
		end
	end
	return false
end

-- The runtime an installed tool asks for in its first line.
local function tool_runtime(name, dir)
	for parent in vim.iter({ { dir }, vim.iter(vim.fs.parents(dir)):totable() }):flatten() do
		local text = read(vim.fs.joinpath(parent, "node_modules/.bin", name))
		if text then
			local shebang = text:match("^#![^\n]*") or ""
			if shebang:find("bun", 1, true) then
				return "bun"
			end
			-- pnpm's launchers are shell scripts that call node
			return (shebang:find("node", 1, true) or text:find("exec node", 1, true)) and "node" or nil
		end
	end
end

local function command_runtime(command, dir, scripts, force_bun, depth)
	-- the last command of a chain is the one that stays running
	local last =
		vim.trim(vim.split(command, "%s*[;&|]+%s*", { trimempty = true })[1] and command:match("[^;&|]+%s*$") or "")
	local words = vim.split(last, "%s+", { trimempty = true })
	while words[1] and (words[1]:match("^[%w_]+=") or words[1] == "cross-env") do
		table.remove(words, 1)
	end
	local first = table.remove(words, 1)
	if not first then
		return nil
	elseif first == "node" then
		return force_bun and "bun" or "node"
	elseif first ~= "bun" and first ~= "bunx" then
		return force_bun and tool_runtime(first, dir) and "bun" or tool_runtime(first, dir)
	end

	while words[1] and (words[1]:sub(1, 1) == "-" or words[1] == "run" or words[1] == "x") do
		if words[1] == "--bun" or words[1] == "-b" then
			return "bun"
		elseif words[1]:match("^%-%-filter") or words[1] == "-F" then
			return nil -- runs scripts of other packages
		end
		table.remove(words, 1)
	end
	local target = words[1]
	if not target then
		return nil
	elseif target == "test" and last:match("^%S*%s*test") or target:find("[/.]") then
		return "bun" -- bun's own test runner, or a file
	elseif scripts[target] and depth < 5 then
		return command_runtime(scripts[target], dir, scripts, force_bun, depth + 1)
	end
	return force_bun and "bun" or tool_runtime(target, dir)
end

-- The scripts of the package in `dir` that run on Node or Bun, dev and start first:
-- { { name, command, runtime = "node" | "bun" }, ... }
function M.scripts(dir)
	local ok, pkg = pcall(vim.json.decode, read(vim.fs.joinpath(dir, "package.json")) or "")
	local scripts = ok and type(pkg) == "table" and type(pkg.scripts) == "table" and pkg.scripts or {}
	local force_bun = M.runner(dir) == "bun" and always_bun(dir)
	local found = {}
	for name, command in pairs(scripts) do
		local runtime = command_runtime(command, dir, scripts, force_bun, 0)
		if runtime then
			table.insert(found, { name = name, command = command, runtime = runtime })
		end
	end
	local first = { dev = 1, start = 2 }
	table.sort(found, function(a, b)
		local x, y = first[a.name] or 3, first[b.name] or 3
		if x ~= y then
			return x < y
		end
		return a.name < b.name
	end)
	return found
end

-- A bun script as a shell command whose last program replaces the shell, so
-- stopping the debugger stops bun and not just the shell around it.
-- Returns nil when the command doesn't start bun itself.
function M.exec(command)
	local head, last = command:match("^(.*[;&|]%s*)([^;&|]+)$")
	if not head then
		head, last = "", command
	end
	local env, rest = "", last
	while rest:match("^[%w_]+=%S*%s+") do
		local assignment = rest:match("^[%w_]+=%S*%s+")
		env, rest = env .. assignment, rest:sub(#assignment + 1)
	end
	return rest:match("^bun%s") and head .. env .. "exec " .. rest or nil
end

return M
