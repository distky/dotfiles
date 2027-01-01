-- Which TypeScript a trusted project's language server runs, and where it starts.
-- The same choices as nvim-lspconfig's lsp/tsc.lua, which runs `tsc --version` for
-- them and makes Neovim wait; here the version is read from the package.
local M = {}

local PACKAGES = { typescript = true, ["@typescript/native-preview"] = true }

local function package_version(path)
	local file = io.open(path)
	local ok, package = pcall(vim.json.decode, file and file:read("*a") or "")
	if file then
		file:close()
	end
	return ok and type(package) == "table" and PACKAGES[package.name] and package.version or nil
end

-- Major version of the command `bin`, or nil when it can't be run.
local function major(bin)
	local path = vim.fn.exepath(bin)
	if path == "" then
		return nil
	end
	local found
	local target = vim.uv.fs_realpath(path) or path
	local folder = vim.fs.root(vim.fs.dirname(target), "package.json")
	if folder then
		found = package_version(folder .. "/package.json")
	end
	if not found then -- a script instead of a link, as pnpm writes
		local out = vim.system({ bin, "--version" }, { text = true }):wait()
		found = out.code == 0 and out.stdout or ""
	end
	local version = vim.version.parse(found)
	return version and version.major
end

-- The command to run in `root`: the project's own where it has a language server
-- (TypeScript 7 and newer), else the installed one.
function M.find(root)
	for _, name in ipairs({ "tsc", "tsgo" }) do
		for _, bin in ipairs({ vim.fs.joinpath(root, "node_modules/.bin", name), name }) do
			if (major(bin) or 0) >= 7 then
				return bin
			end
		end
	end
end

-- The project of a file, or nil when Deno's own server should take it.
function M.root(bufnr)
	local locks = { "package-lock.json", "yarn.lock", "pnpm-lock.yaml", "bun.lockb", "bun.lock" }
	local project = vim.fs.root(bufnr, { locks, { ".git" } })
	local deno = vim.fs.root(bufnr, { "deno.json", "deno.jsonc" })
	local deno_lock = vim.fs.root(bufnr, "deno.lock")
	if (deno_lock and (not project or #deno_lock > #project)) or (deno and (not project or #deno >= #project)) then
		return nil
	end
	return project or vim.fn.getcwd()
end

return M
