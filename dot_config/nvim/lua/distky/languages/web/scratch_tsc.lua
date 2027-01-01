-- Lets tsc work on scratch buffers (distky/scratch.lua). snacks names them
-- <hash>.<filetype>, which tsc refuses, and keeps them away from the project, whose
-- packages are then not found. So tsc is told that the buffer is a file in the
-- folder it was made for. No such file is written. A tsconfig.json whose `include`
-- leaves that folder out leaves the buffer out too, without its settings and aliases.
local M = {}

local EXTENSIONS = { typescript = "ts", javascript = "js", typescriptreact = "tsx", javascriptreact = "jsx" }

-- Makes the file a module, as it is to the bun that runs it: top-level await is
-- allowed and its names don't clash with globals or with other scratch files. The
-- server gets it after the buffer's text, so no position in the buffer moves.
local MODULE = ";export {}\n"

-- The folder a scratch file was made for.
function M.folder(path)
	local ok, meta = pcall(function()
		return vim.json.decode(table.concat(vim.fn.readfile(path .. ".meta"), "\n"))
	end)
	if ok and meta.cwd and vim.fn.isdirectory(meta.cwd) == 1 then
		return meta.cwd
	end
	return vim.fs.dirname(path)
end

local function swap(value, names)
	if type(value) == "string" then
		return names[value] or value
	elseif type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, item in pairs(value) do
		copy[names[key] or key] = swap(item, names)
	end
	return setmetatable(copy, getmetatable(value))
end

local function without(map, key)
	local copy = {}
	for name, value in pairs(map) do
		if name ~= key then
			copy[name] = value
		end
	end
	return copy
end

-- A message under the other names, and itself, not a copy, where there are none.
local function rename(value, names)
	if next(names) == nil then
		return value
	end
	return swap(value, names)
end

local function uri_of(params)
	return type(params) == "table" and params.textDocument and params.textDocument.uri
end

-- `start` is vim.lsp.rpc.start with the command filled in.
function M.wrap(start, dispatchers)
	local scratch = require("distky.scratch")
	-- Buffer's URI -> the server's, and back, for the scratch buffers open in it.
	-- Forgetting one makes new tables, so that an answer still on its way is read
	-- with the names of when it was asked.
	local there, here = {}, {}

	local rpc = start({
		notification = function(method, params)
			return dispatchers.notification(method, rename(params, here))
		end,
		server_request = function(method, params)
			local result, err = dispatchers.server_request(method, rename(params, here))
			return rename(result, there), err
		end,
		on_exit = dispatchers.on_exit,
		on_error = dispatchers.on_error,
	})

	local function outgoing(method, params)
		local uri = uri_of(params)
		if method == "textDocument/didOpen" then
			local path = vim.uri_to_fname(uri)
			local stem, filetype = path:match("([^/]+)%.(%a+)$")
			if EXTENSIONS[filetype] and scratch.owns(path) then
				local name = ("%s/%s.scratch.%s"):format(M.folder(path), stem, EXTENSIONS[filetype])
				there[uri], here[vim.uri_from_fname(name)] = vim.uri_from_fname(name), uri
			end
		end
		local sent = rename(params, there)
		if there[uri] and method == "textDocument/didOpen" then
			sent.textDocument.text = sent.textDocument.text .. MODULE
		elseif there[uri] and method == "textDocument/didChange" then
			for _, change in ipairs(sent.contentChanges) do
				if not change.range then
					change.text = change.text .. MODULE
				end
			end
		end
		return sent
	end

	-- A formatter's changes to the added line must not reach the buffer.
	local function inside(edits, uri)
		local lines = vim.api.nvim_buf_line_count(vim.uri_to_bufnr(uri))
		return vim.tbl_filter(function(edit)
			return edit.range.start.line < lines
		end, edits)
	end

	return {
		request = function(method, params, callback, ...)
			local uri = uri_of(params)
			local sent = outgoing(method, params)
			local names, ours = here, there[uri] ~= nil
			return rpc.request(method, sent, function(err, result, ...)
				result = rename(result, names)
				if ours and method:find("ormatting$") and type(result) == "table" then
					result = inside(result, uri)
				end
				return callback(err, result, ...)
			end, ...)
		end,
		notify = function(method, params)
			local ok = rpc.notify(method, outgoing(method, params))
			local uri = method == "textDocument/didClose" and uri_of(params)
			if uri and there[uri] then
				there, here = without(there, uri), without(here, there[uri])
			end
			return ok
		end,
		is_closing = rpc.is_closing,
		terminate = rpc.terminate,
	}
end

return M
