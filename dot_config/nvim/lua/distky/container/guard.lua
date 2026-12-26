-- What a language server in the Java container may have Neovim do on the host.
-- Build code runs next to the servers and can speak for them, and Neovim obeys a
-- server: it creates, moves and deletes the files an edit names, and opens any
-- address. So every message is checked here before anything else sees it:
--   edits   only of files in the workspace's folders
--   opening only those files, library classes (jdt://) and web pages
local workspaces = require("distky.container.workspaces")

local M = {}

-- Whether a server of the workspace may touch the file a URI names.
local function in_workspace(ws, uri)
	if type(uri) ~= "string" or not uri:find("^file:") then
		return false
	end
	local ok, path = pcall(vim.uri_to_fname, uri)
	return ok and workspaces.covers(ws, path)
end

local function shown(uri)
	return type(uri) == "string" and uri or vim.inspect(uri)
end

-- The first URI outside the workspace that a WorkspaceEdit's documentChanges name.
local function outside_document_changes(ws, changes)
	for _, change in pairs(changes) do
		if type(change) ~= "table" then
			return shown(change)
		end
		local uris
		if change.kind == "rename" then
			uris = { change.oldUri or "?", change.newUri or "?" }
		elseif change.kind == "create" or change.kind == "delete" then
			uris = { change.uri or "?" }
		else
			local document = change.textDocument
			uris = { type(document) == "table" and document.uri or "?" }
		end
		for _, uri in ipairs(uris) do
			if not in_workspace(ws, uri) then
				return shown(uri)
			end
		end
	end
end

-- The first URI outside the workspace that any edit in a message names, or nil.
-- Edits come in many wrappings (code actions, command arguments, jdtls's own
-- requests), so this looks for their two forms anywhere.
function M.outside(ws, message)
	if type(message) ~= "table" then
		return nil
	end
	if type(message.documentChanges) == "table" then
		local uri = outside_document_changes(ws, message.documentChanges)
		if uri then
			return uri
		end
	end
	if type(message.changes) == "table" then
		for uri in pairs(message.changes) do
			-- a list is something else that is also called "changes"
			if type(uri) == "string" and not in_workspace(ws, uri) then
				return uri
			end
		end
	end
	for _, value in pairs(message) do
		local uri = M.outside(ws, value)
		if uri then
			return uri
		end
	end
end

local function may_show(ws, params)
	local uri = type(params) == "table" and params.uri
	if type(uri) ~= "string" then
		return false
	elseif params.external then
		return uri:find("^https?://") ~= nil
	end
	return uri:find("^jdt://") ~= nil or in_workspace(ws, uri)
end

local function refuse(ws, name, what)
	local message = string.format("Refused %s from %s: it is outside %s", what, name, ws.name)
	vim.schedule(function()
		vim.notify(message, vim.log.levels.WARN, { title = "Java container" })
	end)
	return message
end

local function failure(message)
	return vim.lsp.rpc_response_error(vim.lsp.protocol.ErrorCodes.InvalidParams, message)
end

-- Start a server with `start(dispatchers)` and check both directions it can
-- reach Neovim by: its own requests, and its answers to ours.
function M.start(ws, name, dispatchers, start)
	local process = start(vim.tbl_extend("force", dispatchers, {
		server_request = function(method, params)
			if method == "window/showDocument" and not may_show(ws, params) then
				refuse(ws, name, "opening " .. shown(type(params) == "table" and params.uri or params))
				return { success = false }
			end
			local uri = M.outside(ws, params)
			if uri then
				local message = refuse(ws, name, "an edit of " .. uri)
				if method == "workspace/applyEdit" then
					return { applied = false, failureReason = message }
				end
				return nil, failure(message)
			end
			return dispatchers.server_request(method, params)
		end,
		notification = function(method, params)
			local uri = M.outside(ws, params)
			if uri then
				refuse(ws, name, "an edit of " .. uri)
				return
			end
			return dispatchers.notification(method, params)
		end,
	}))
	local request = process and process.request
	if request then
		process.request = function(method, params, callback, ...)
			return request(method, params, callback and function(err, result, ...)
				local uri = M.outside(ws, result)
				if uri then
					return callback(failure(refuse(ws, name, "an edit of " .. uri)), nil, ...)
				end
				return callback(err, result, ...)
			end, ...)
		end
	end
	return process
end

return M
