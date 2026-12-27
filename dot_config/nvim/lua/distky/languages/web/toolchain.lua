-- Project toolchain (see GLOSSARY.md): which linters and which single formatter a
-- JS/TS project declares. Only the web language pack reads this.
--
--   resolve(bufnr)       -> { root, linters = { <tool> = true }, formatter,
--                             evidence = { <tool> = why }, missing = { <tool> = binary } }
--   formatter_for(bufnr) -> <tool>, why   -- the formatter for this buffer's filetype
--   forget(dir)          -- drop cached answers for dir and everything below it
--
-- Every tool is one tool profile in PROFILES; nothing below names a tool except
-- the defaults and the prettier fallback.
--
-- Linters and the formatter are decided independently, each from the nearest
-- package.json (up to the .git root) that declares one, using the first signal
-- that says anything:
--   1. a script body or lint-staged command runs the tool (whole command words)
--   2. the tool is in dependencies / devDependencies, or its package-level
--      config says so (bunfig.toml with a [fmt] section)
--   3. config files, only when there is no package.json at all
-- Config files rank last because they linger after migrations.
-- Every declared linter runs; two declared formatters resolve to the one in a
-- format/fmt script, then prettier. Nothing declared: oxlint + oxfmt.
-- A formatter that can't handle a filetype (`unsupported`) falls back to
-- prettier for that filetype only. oxfmt formats .svelte natively since 0.84.
local M = {}

local function bunfig_has_fmt(dir)
	local ok, lines = pcall(vim.fn.readfile, dir .. "/bunfig.toml")
	if not ok then
		return nil
	end
	for _, line in ipairs(lines) do
		if line:match("^%s*%[fmt[%]%.]") then
			return "[fmt] in " .. vim.fn.fnamemodify(dir .. "/bunfig.toml", ":~")
		end
	end
end

-- A tool profile:
--   name         tool name, also the conform formatter name
--   command      command words that run it in a script ("bun fmt")
--   deps         package names that declare it in (dev)dependencies
--   probe(dir)   package-level config that declares it -> evidence or nil
--   config_files files that declare it when there is no package.json
--   unsupported  filetypes it can't format
--   binary       executable that must be on PATH (system tools only)
local PROFILES = {
	linter = {
		{
			name = "oxlint",
			command = "oxlint",
			deps = { "oxlint" },
			config_files = { ".oxlintrc.json", ".oxlintrc.jsonc", "oxlint.config.ts" },
		},
		{
			name = "eslint",
			command = "eslint",
			deps = { "eslint" },
			config_files = {
				"eslint.config.js",
				"eslint.config.mjs",
				"eslint.config.cjs",
				"eslint.config.ts",
				"eslint.config.mts",
				"eslint.config.cts",
				".eslintrc",
				".eslintrc.js",
				".eslintrc.cjs",
				".eslintrc.json",
				".eslintrc.yaml",
				".eslintrc.yml",
			},
		},
	},
	formatter = {
		{
			name = "oxfmt",
			command = "oxfmt",
			deps = { "oxfmt" },
			config_files = { ".oxfmtrc.json", ".oxfmtrc.jsonc", "oxfmt.config.ts", "oxfmt.config.mts" },
		},
		{
			name = "prettier",
			command = "prettier",
			deps = { "prettier" },
			config_files = {
				".prettierrc",
				".prettierrc.json",
				".prettierrc.json5",
				".prettierrc.yaml",
				".prettierrc.yml",
				".prettierrc.toml",
				".prettierrc.js",
				".prettierrc.cjs",
				".prettierrc.mjs",
				".prettierrc.ts",
				"prettier.config.js",
				"prettier.config.cjs",
				"prettier.config.mjs",
				"prettier.config.ts",
			},
		},
		{
			-- bun.lock alone only means bun is the package manager.
			name = "bun",
			command = "bun fmt",
			probe = bunfig_has_fmt,
			binary = "bun",
		},
	},
}

local DEFAULT = { linter = "oxlint", formatter = "oxfmt" }
local FALLBACK_FORMATTER = "prettier"

local by_name = {}
for _, profiles in pairs(PROFILES) do
	for _, profile in ipairs(profiles) do
		by_name[profile.name] = profile
	end
end

local cache = {} -- buffer directory -> resolved toolchain

local function read_json(path)
	local ok, lines = pcall(vim.fn.readfile, path)
	if not ok then
		return nil
	end
	local decoded, data = pcall(vim.json.decode, table.concat(lines, "\n"))
	if decoded and type(data) == "table" then
		return data
	end
end

-- "npx eslint ." and "node_modules/.bin/eslint" run eslint;
-- "eslint-plugin-foo" and "@eslint/js" do not.
local function runs(command, words)
	return (" " .. command .. " "):find("[%s;&|%(\"'/]" .. vim.pesc(words) .. "[%s;&|%)\"']") ~= nil
end

-- Every command the package runs: script bodies and lint-staged entries.
local function commands(pkg)
	local list = {}
	if type(pkg.scripts) == "table" then
		for name, body in pairs(pkg.scripts) do
			if type(body) == "string" then
				table.insert(list, { name = name, source = string.format("script %q", name), body = body })
			end
		end
	end
	if type(pkg["lint-staged"]) == "table" then
		for _, entry in pairs(pkg["lint-staged"]) do
			for _, body in ipairs(type(entry) == "table" and entry or { entry }) do
				if type(body) == "string" then
					table.insert(list, { name = "lint-staged", source = "lint-staged", body = body })
				end
			end
		end
	end
	table.sort(list, function(a, b)
		return a.source < b.source
	end)
	return list
end

-- tool -> { evidence, format_script } for the tools of `kind` the package in
-- `dir` declares, or nil when it declares none.
local function declared_by_package(pkg, dir, kind, where)
	local found = {}
	for _, cmd in ipairs(commands(pkg)) do
		for _, profile in ipairs(PROFILES[kind]) do
			if runs(cmd.body, profile.command) then
				found[profile.name] = found[profile.name] or { evidence = cmd.source .. " in " .. where }
				if cmd.name:find("format") or cmd.name:find("fmt") then
					found[profile.name].format_script = true
				end
			end
		end
	end
	if next(found) then
		return found
	end

	for _, profile in ipairs(PROFILES[kind]) do
		for _, field in ipairs({ "dependencies", "devDependencies" }) do
			for _, dep in ipairs(profile.deps or {}) do
				if not found[profile.name] and type(pkg[field]) == "table" and pkg[field][dep] then
					found[profile.name] = { evidence = field .. " in " .. where }
				end
			end
		end
		local why = not found[profile.name] and profile.probe and profile.probe(dir)
		if why then
			found[profile.name] = { evidence = why }
		end
	end
	return next(found) and found or nil
end

local function declared_by_config_files(dir, stop, kind)
	local found, root = {}, nil
	for _, profile in ipairs(PROFILES[kind]) do
		local hit = profile.config_files
			and vim.fs.find(profile.config_files, { path = dir, upward = true, stop = stop })[1]
		if hit then
			found[profile.name] = { evidence = "config file " .. vim.fn.fnamemodify(hit, ":~") }
			root = root or vim.fs.dirname(hit)
		end
	end
	if next(found) then
		return found, root
	end
end

local function pick_formatter(found)
	local names = vim.tbl_keys(found)
	if #names == 1 then
		return names[1]
	end
	local scripted = vim.tbl_filter(function(tool)
		return found[tool].format_script
	end, names)
	if #scripted == 1 then
		return scripted[1]
	end
	return FALLBACK_FORMATTER
end

local function resolve_dir(dir)
	local git_root = vim.fs.root(dir, ".git")
	local decided = {} -- kind -> { found = ..., dir = ... }
	local nearest_package

	local d = dir
	while true do
		local path = d .. "/package.json"
		if vim.uv.fs_stat(path) then
			nearest_package = nearest_package or d
			local pkg = read_json(path) or {}
			local where = vim.fn.fnamemodify(path, ":~")
			for kind in pairs(PROFILES) do
				if not decided[kind] then
					local found = declared_by_package(pkg, d, kind, where)
					if found then
						decided[kind] = { found = found, dir = d }
					end
				end
			end
		end
		local parent = vim.fs.dirname(d)
		if (decided.linter and decided.formatter) or d == git_root or parent == d then
			break
		end
		d = parent
	end

	if not nearest_package then
		local stop = git_root and vim.fs.dirname(git_root) or nil
		for kind in pairs(PROFILES) do
			local found, root = declared_by_config_files(dir, stop, kind)
			if found then
				decided[kind] = { found = found, dir = root }
			end
		end
	end

	local result = { linters = {}, evidence = {}, missing = {} }

	local linters = decided.linter and decided.linter.found
		or { [DEFAULT.linter] = { evidence = "default (nothing declared)" } }
	for tool, info in pairs(linters) do
		result.linters[tool] = true
		result.evidence[tool] = info.evidence
	end

	if decided.formatter then
		result.formatter = pick_formatter(decided.formatter.found)
		result.evidence[result.formatter] = decided.formatter.found[result.formatter].evidence
	else
		result.formatter = DEFAULT.formatter
		result.evidence[result.formatter] = "default (nothing declared)"
	end

	for tool in pairs(vim.tbl_extend("force", { [result.formatter] = true }, result.linters)) do
		local binary = by_name[tool].binary
		if binary and vim.fn.executable(binary) == 0 then
			result.missing[tool] = binary
		end
	end

	result.root = (decided.linter and decided.linter.dir) or nearest_package or git_root or dir
	return result
end

local function bufnr_of(bufnr)
	return bufnr == 0 and vim.api.nvim_get_current_buf() or bufnr
end

function M.resolve(bufnr)
	local name = vim.api.nvim_buf_get_name(bufnr_of(bufnr))
	local dir = vim.fs.normalize(name ~= "" and vim.fs.dirname(name) or assert(vim.uv.cwd()))
	cache[dir] = cache[dir] or resolve_dir(dir)
	return cache[dir]
end

-- The project formatter, or prettier when it can't handle this filetype.
function M.formatter_for(bufnr)
	local tc = M.resolve(bufnr)
	local ft = vim.bo[bufnr_of(bufnr)].filetype
	local unsupported = by_name[tc.formatter].unsupported or {}
	if unsupported[ft] then
		return FALLBACK_FORMATTER, string.format("%s can't format %s", tc.formatter, ft)
	end
	return tc.formatter, tc.evidence[tc.formatter]
end

function M.forget(dir)
	dir = vim.fs.normalize(vim.uv.fs_realpath(dir) or dir)
	for key in pairs(cache) do
		if key == dir or key:sub(1, #dir + 1) == dir .. "/" then
			cache[key] = nil
		end
	end
end

-- Saving a package.json or lint/format config re-resolves on the next lookup.
-- Already-attached language servers keep running until <leader>rs.
local watched = { "package.json", "bunfig.toml" }
for _, profile in pairs(by_name) do
	vim.list_extend(watched, profile.config_files or {})
end
vim.api.nvim_create_autocmd("BufWritePost", {
	group = vim.api.nvim_create_augroup("distky.web_toolchain", {}),
	pattern = watched,
	callback = function(ev)
		M.forget(vim.fs.dirname(vim.fs.normalize(ev.match)))
	end,
})

vim.api.nvim_create_user_command("WebToolchain", function()
	local tc = M.resolve(0)
	local lines = { "root: " .. vim.fn.fnamemodify(tc.root, ":~") }
	local names = vim.tbl_keys(tc.linters)
	table.sort(names)
	for _, tool in ipairs(names) do
		table.insert(lines, string.format("linter:    %s ← %s", tool, tc.evidence[tool]))
	end
	table.insert(lines, string.format("formatter: %s ← %s", tc.formatter, tc.evidence[tc.formatter]))
	local unsupported = vim.tbl_keys(by_name[tc.formatter].unsupported or {})
	table.sort(unsupported)
	for _, ft in ipairs(unsupported) do
		table.insert(lines, string.format("  %s: %s ← %s can't format it", ft, FALLBACK_FORMATTER, tc.formatter))
	end
	local level = vim.log.levels.INFO
	for tool, binary in pairs(tc.missing) do
		table.insert(lines, string.format("MISSING: %s needs `%s` on PATH", tool, binary))
		level = vim.log.levels.WARN
	end
	vim.notify(table.concat(lines, "\n"), level, { title = "Web toolchain" })
end, { desc = "Show the project toolchain resolved for this buffer" })

return M
