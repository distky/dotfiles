-- Language packs: everything one language stack needs, declared in one file.
-- Each pack in `packs` returns plain data:
--
--   servers    = { <lspconfig name> = <vim.lsp.config overrides> }
--                a server installs through Mason unless it sets install = "system"
--                (on PATH) or "container" (in the Java container image, where its
--                cmd then runs; see lua/distky/container/server.lua). A container
--                server gives its filetypes, and may give takes(bufnr) to pick
--                among files of those types, and needs = <another container
--                server> to have that one running too
--   formatters = { <filetype> = { <conform formatter>, ... } or function(bufnr) -> list }
--   formatter_defs = { <name> = <conform formatter definition> }  -- tools conform doesn't ship
--   parsers    = { <treesitter parser>, ... }
--   debuggers  = { <filetype> = { server, adapters, configurations } }
--                server: the language server a session depends on, if any
--                adapters: nvim-dap adapters by configuration type
--                configurations(bufnr): called in a coroutine, returns what to offer
--   runners    = { <filetype> = argv }  -- runs a scratch buffer, given on stdin
--   mason      = { <extra Mason package>, ... }  -- non-server tools, e.g. formatters
--
-- This module merges the packs once. The LSP layer, mason, the formatting owner,
-- the debugging owner and treesitter each read only their own key of the result.
local packs = { "web", "lua", "python", "rust", "java", "docker", "notes" }

local M = {
	servers = {}, -- name -> vim.lsp.config overrides (install field stripped)
	install = {}, -- Mason packages / lspconfig names for mason-tool-installer
	formatters_by_ft = {}, -- filetype -> conform formatter list
	formatter_defs = {}, -- conform formatter name -> definition
	parsers = {}, -- treesitter parsers
	debuggers = {}, -- filetype -> debugger
	runners = {}, -- filetype -> argv that runs code from stdin
}

local owner = { servers = {}, formatters = {}, formatter_defs = {}, debuggers = {}, runners = {}, install = {} }

local function claim(kind, key, pack)
	local prev = owner[kind][key]
	if prev then
		error(string.format("language packs %q and %q both declare %s %q", prev, pack, kind, key))
	end
	owner[kind][key] = pack
end

local function add_install(name, pack)
	if owner.install[name] then
		return -- shared tools (e.g. a formatter two packs use) install once
	end
	owner.install[name] = pack
	table.insert(M.install, name)
end

for _, pack in ipairs(packs) do
	local spec = require("distky.languages." .. pack)

	local names = vim.tbl_keys(spec.servers or {})
	table.sort(names)
	for _, name in ipairs(names) do
		claim("servers", name, pack)
		local config = vim.deepcopy(spec.servers[name])
		local install = config.install or "mason"
		config.install = nil
		M.servers[name] = config
		if install == "mason" then
			add_install(name, pack)
		elseif install == "container" then
			M.servers[name] = require("distky.container.server").config(name, config)
		end
	end

	for ft, list in pairs(spec.formatters or {}) do
		claim("formatters", ft, pack)
		M.formatters_by_ft[ft] = list
	end

	for name, def in pairs(spec.formatter_defs or {}) do
		claim("formatter_defs", name, pack)
		M.formatter_defs[name] = def
	end

	for ft, debugger in pairs(spec.debuggers or {}) do
		claim("debuggers", ft, pack)
		M.debuggers[ft] = debugger
	end

	for ft, argv in pairs(spec.runners or {}) do
		claim("runners", ft, pack)
		M.runners[ft] = argv
	end

	vim.list_extend(M.parsers, spec.parsers or {})

	for _, tool in ipairs(spec.mason or {}) do
		add_install(tool, pack)
	end
end

return M
