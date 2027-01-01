-- Svelte / TypeScript web stack. The linters and formatter follow the project
-- toolchain (web/toolchain.lua): oxlint + oxfmt by default, ESLint, Prettier
-- or Bun when the project's package.json declares them. :WebToolchain shows why.
-- A formatter that can't handle a filetype falls back to prettier (none today:
-- oxfmt formats .svelte natively since 0.84). Debugging: web/debug.lua.
-- Nothing of a project runs before it is trusted: web/trust.lua.
local toolchain = require("distky.languages.web.toolchain")
local trust = require("distky.languages.web.trust")
local tsc = require("distky.languages.web.tsc")
local scratch_tsc = require("distky.languages.web.scratch_tsc")

local debugger = require("distky.languages.web.debug")

-- Without --no-install, bun downloads a package that isn't there.
local bun = { "bun", "run", "--no-install", "-" }

local warned = {} -- project root -> true once a missing formatter was reported

local function project_formatter(bufnr)
	local name = vim.api.nvim_buf_get_name(bufnr)
	if name ~= "" and trust.has_code(name) and not trust.trusted(name) then
		return {} -- the formatting owner falls back to a language server
	end
	local tc = toolchain.resolve(bufnr)
	local formatter = toolchain.formatter_for(bufnr)
	local binary = tc.missing[formatter]
	if binary and not warned[tc.root] then
		warned[tc.root] = true
		vim.notify(
			string.format("%s formats this project but `%s` is not on PATH", formatter, binary),
			vim.log.levels.WARN,
			{ title = "Web toolchain" }
		)
	end
	return { formatter }
end

-- nvim-lspconfig's own config for a server, so overrides can wrap it. Loaded
-- once.
local defaults = {}
local function lspconfig_default(name)
	if not defaults[name] then
		local file = vim.api.nvim_get_runtime_file("lsp/" .. name .. ".lua", false)[1]
		defaults[name] = file and dofile(file) or {}
	end
	return defaults[name]
end

-- A root_dir for a server that always runs project code: only in trusted projects.
local function when_trusted(find_root)
	return function(bufnr, on_dir)
		find_root(bufnr, function(root)
			if root and trust.gate(bufnr, root) then
				on_dir(root)
			end
		end)
	end
end

local function default_root(name)
	return function(bufnr, on_dir)
		local find_root = lspconfig_default(name).root_dir
		if find_root then
			find_root(bufnr, on_dir)
		end
	end
end

-- The project's own server where it is trusted, else the installed one.
local function own_or_installed(name, installed)
	return function(dispatchers, config)
		if trust.trusted(config.root_dir) then
			return lspconfig_default(name).cmd(dispatchers, config)
		end
		return vim.lsp.rpc.start(installed, dispatchers)
	end
end

-- Where tsc starts in an untrusted project.
local function untrusted_tsc_root(path)
	if vim.fs.root(path, { "deno.json", "deno.jsonc", "deno.lock" }) then
		return nil
	end
	return trust.root(path)
end

-- Where tsc starts for a scratch buffer: where it does for a file in the folder it
-- was made for, asked about like one, or outside a project in the scratch folder.
local function scratch_tsc_root(bufnr, on_dir)
	local folder = scratch_tsc.folder(vim.api.nvim_buf_get_name(bufnr))
	local project = vim.fs.root(folder, ".git") or trust.has_code(folder)
	if not project or folder == vim.fs.normalize(assert(vim.uv.os_homedir())) then
		return on_dir(require("distky.scratch").dir)
	end
	trust.gate(bufnr, folder) -- while it is unanswered, attaches the buffer afterwards
	local trusted = trust.answer(folder)
	if trusted == nil then
		return
	end
	local root
	if trusted then
		root = tsc.root(folder)
		if root then
			trust.gate(bufnr, root)
			root = trust.trusted(root) and root or nil
		end
	else
		root = untrusted_tsc_root(folder)
	end
	if root then
		on_dir(root)
	end
end

-- Whether a tsconfig/jsconfig under `root` registers a TypeScript content mapper.
local function has_content_mappers(root)
	local function skip(dir)
		return not vim.startswith(vim.fs.basename(dir), ".") and vim.fs.basename(dir) ~= "node_modules"
	end
	for path, kind in vim.fs.dir(root, { depth = 5, skip = skip }) do
		if kind == "file" and vim.fs.basename(path):match("^[tj]sconfig.*%.json$") then
			local file = io.open(vim.fs.joinpath(root, path))
			local text = file and file:read("*a") or ""
			if file then
				file:close()
			end
			if text:find('"contentMappers"', 1, true) then
				return true
			end
		end
	end
	return false
end

-- Inlay hints for Svelte, shown with <leader>uh.
local inlay_hints = {
	parameterNames = { enabled = "literals", suppressWhenArgumentMatchesName = true },
	parameterTypes = { enabled = true },
	variableTypes = { enabled = true },
	propertyDeclarationTypes = { enabled = true },
	functionLikeReturnTypes = { enabled = true },
	enumMemberValues = { enabled = true },
}

return {
	servers = {
		-- svelte uses nvim-lspconfig's defaults and inlay hints: it already notifies on JS/TS writes.
		-- Untrusted, it leaves svelte.config.js and the project's packages alone.
		svelte = {
			root_dir = function(bufnr, on_dir)
				default_root("svelte")(bufnr, function(root)
					if trust.gate(bufnr, root) ~= nil then
						on_dir(root)
					end
				end)
			end,
			cmd = own_or_installed("svelte", { "svelteserver", "--stdio" }),
			settings = {
				typescript = { inlayHints = inlay_hints },
				javascript = { inlayHints = inlay_hints },
			},
			before_init = function(params, config)
				params.initializationOptions = vim.tbl_extend("force", params.initializationOptions or {}, {
					isTrusted = trust.trusted(config.root_dir),
				})
			end,
		},
		-- TypeScript 7's native (Go) server instead of ts_ls/tsserver: far less
		-- RAM, and one instance covers a whole monorepo. It is the project's
		-- own when that is >= 7, else Mason's: web/tsc.lua.
		tsc = {
			root_dir = function(bufnr, on_dir)
				if require("distky.scratch").owns(vim.api.nvim_buf_get_name(bufnr)) then
					return scratch_tsc_root(bufnr, on_dir)
				end
				local trusted = trust.answer(vim.api.nvim_buf_get_name(bufnr))
				if trusted == nil then
					return
				elseif trusted then
					-- its root can be another project, whose tsc this would run
					local root = tsc.root(bufnr)
					if root and trust.gate(bufnr, root) then
						on_dir(root)
					end
					return
				end
				local root = untrusted_tsc_root(vim.api.nvim_buf_get_name(bufnr))
				if root then
					on_dir(root)
				end
			end,
			cmd = function(dispatchers, config)
				local bin = trust.trusted(config.root_dir) and tsc.find(config.root_dir) or "tsc"
				return scratch_tsc.wrap(function(handlers)
					return vim.lsp.rpc.start({ bin, "--lsp", "--stdio" }, handlers)
				end, dispatchers)
			end,
			-- A project whose linter refuses `contentMappers` keeps them in this file; the
			-- server prefers it where it exists and uses tsconfig.json otherwise.
			settings = {
				typescript = { customConfigFileName = "tsconfig.check.json" },
				-- over nvim-lspconfig's, which shows return and variable types too
				["js/ts"] = {
					inlayHints = {
						functionLikeReturnTypes = { enabled = false },
						variableTypes = { enabled = false },
					},
				},
			},
			-- Content mappers (e.g. @sveltejs/ts-content-mapper) run a command the
			-- project chooses, so only a trusted project gets them. This is
			-- tsc's --runExternalCode; `tsc --lsp` 7.1 only takes it as an init option.
			before_init = function(params, config)
				local root = config.root_dir
				if root and has_content_mappers(root) and trust.trusted(root) then
					params.initializationOptions =
						vim.tbl_extend("force", params.initializationOptions or {}, { runExternalCode = true })
				end
			end,
		},
		-- The installed ones: they need nothing from the project, so nothing to ask.
		html = { cmd = { "vscode-html-language-server", "--stdio" } },
		cssls = { cmd = { "vscode-css-language-server", "--stdio" } },
		tailwindcss = {
			root_dir = when_trusted(function(bufnr, on_dir)
				if vim.bo[bufnr].filetype ~= "markdown" then
					default_root("tailwindcss")(bufnr, on_dir)
				end
			end),
		},
		emmet_ls = {
			filetypes = { "html", "typescriptreact", "javascriptreact", "css", "sass", "scss", "less", "svelte" },
		},
		-- oxlint needs no config file, so it attaches wherever the project
		-- toolchain includes it, including projects that declare nothing.
		oxlint = {
			root_dir = when_trusted(function(bufnr, on_dir)
				local tc = toolchain.resolve(bufnr)
				if tc.linters.oxlint then
					on_dir(tc.root)
				end
			end),
		},
		-- eslint attaches only when the project toolchain includes it, and then
		-- lspconfig's own root_dir still requires an ESLint config file.
		eslint = {
			root_dir = when_trusted(function(bufnr, on_dir)
				if toolchain.resolve(bufnr).linters.eslint then
					default_root("eslint")(bufnr, on_dir)
				end
			end),
		},
	},
	formatters = {
		javascript = project_formatter,
		typescript = project_formatter,
		javascriptreact = project_formatter,
		typescriptreact = project_formatter,
		css = project_formatter,
		html = project_formatter,
		json = project_formatter,
		yaml = project_formatter,
		markdown = project_formatter,
		svelte = project_formatter,
	},
	formatter_defs = {
		-- --no-script: plain `bun fmt` runs the project's fmt script instead.
		-- --svelte: bun skips .svelte when a Prettier or oxfmt config exists.
		bun = {
			command = "bun",
			args = { "fmt", "--no-script", "--svelte", "--stdin-filepath", "$FILENAME" },
			stdin = true,
		},
	},
	debuggers = {
		javascript = debugger,
		typescript = debugger,
		javascriptreact = debugger,
		typescriptreact = debugger,
		svelte = debugger,
	},
	parsers = { "javascript", "typescript", "tsx", "html", "css", "svelte" },
	runners = { javascript = bun, typescript = bun, javascriptreact = bun, typescriptreact = bun },
	-- bun is a system tool, not installed through Mason
	mason = { "oxfmt", "prettier", "js-debug-adapter" },
}
