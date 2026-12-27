-- Runs a language server in the Java container. Takes the pack's plain config,
-- whose cmd is the command line inside the container, and returns one the LSP
-- layer can enable like any other.
--
-- The pack says which files a server takes: its filetypes and, when those aren't
-- enough, `takes(bufnr)`. The rest of the container module
-- asks M.takes() rather than checking filetypes.
--
-- A server may need another one of the same workspace (`needs`): that one is
-- started first, even with no file of its own open, and kept while it is needed.
local guard = require("distky.container.guard")
local idle = require("distky.lsp_idle")

local M = {}

local servers = {} -- name -> { filetypes, takes } of those that run in the container
local processes = {} -- name -> workspace root -> its connection, from before it is initialized

-- Whether any of them takes the buffer.
function M.takes(bufnr)
	for _, server in pairs(servers) do
		if vim.list_contains(server.filetypes, vim.bo[bufnr].filetype) and server.takes(bufnr) then
			return true
		end
	end
	return false
end

-- The running servers of a workspace's container.
function M.clients(ws)
	return vim.tbl_filter(function(client)
		return servers[client.name] and client.config.root_dir == ws.root and not client:is_stopped()
	end, vim.lsp.get_clients())
end

-- The workspace's running server of that name, or nil.
function M.client(ws, name)
	for _, client in ipairs(vim.lsp.get_clients({ name = name })) do
		if client.config.root_dir == ws.root and not client:is_stopped() then
			return client
		end
	end
end

-- Shut the servers down before their container goes, so they can save their state.
function M.detach(ws)
	for _, client in ipairs(M.clients(ws)) do
		client:stop()
	end
	vim.wait(3000, function()
		return #M.clients(ws) == 0
	end, 20)
end

-- Attach the workspace's open buffers again after its container came back.
function M.attach(ws)
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		local path = vim.api.nvim_buf_get_name(buf)
		if vim.api.nvim_buf_is_loaded(buf) and vim.startswith(path, "/") and M.takes(buf) then
			local owner = require("distky.container").workspace(path)
			if owner and owner.id == ws.id then
				idle.reattach(buf)
			end
		end
	end
end

-- Start a server of the workspace without a buffer, unless it is there already.
-- A buffer of its own attaches to it later.
local function start(ws, name)
	local process = (processes[name] or {})[ws.root]
	if process and not process.is_closing() then
		return
	end
	local config = vim.deepcopy(assert(vim.lsp.config[name]))
	config.root_dir = ws.root
	vim.lsp.start(config, { attach = false })
end

function M.config(name, server)
	assert(server.filetypes, name .. " runs in the container, so its language pack must give its filetypes")
	local takes = server.takes or function(_)
		return true
	end
	servers[name] = { filetypes = server.filetypes, takes = takes }
	local argv, before_init, needs = server.cmd, server.before_init, server.needs
	if needs then
		idle.hold(function(client)
			return client.name == needs and M.client({ root = client.config.root_dir }, name) ~= nil
		end)
	end
	server = vim.tbl_extend("force", server, {
		-- One server covers the whole workspace. Attaching waits for its container,
		-- and never happens for a file in no workspace.
		root_dir = function(bufnr, on_dir)
			if not takes(bufnr) then
				return
			end
			local container = require("distky.container")
			local path = vim.api.nvim_buf_get_name(bufnr)
			local ws = vim.startswith(path, "/") and container.workspace(path)
			if not ws then
				return
			end
			container.start(ws, function(ok)
				if ok and vim.api.nvim_buf_is_valid(bufnr) then
					if needs then
						start(ws, needs)
					end
					on_dir(ws.root)
				end
			end)
		end,
		cmd = function(dispatchers, config)
			local container = require("distky.container")
			local ws = assert(container.workspace(config.root_dir))
			local process = guard.start(ws, name, dispatchers, function(guarded)
				return vim.lsp.rpc.start(container.command(ws, argv), guarded)
			end)
			processes[name] = processes[name] or {}
			processes[name][config.root_dir] = process
			return process
		end,
		before_init = function(params, config)
			-- The server would look for Neovim's pid in the container and exit.
			params.processId = vim.NIL
			local ws = require("distky.container").workspace(config.root_dir)
			params.workspaceFolders = vim.tbl_map(function(folder)
				return { uri = vim.uri.from_fname(folder), name = vim.fs.basename(folder) }
			end, ws and ws.folders or { config.root_dir })
			if before_init then
				before_init(params, config)
			end
		end,
	})
	server.takes, server.needs = nil, nil -- ours, not Neovim's
	return server
end

return M
