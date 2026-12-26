-- Reaching the running jdtls, for features that need more from it than plain LSP.
-- Each workspace has its own, so this never settles for another workspace's.
--
-- A feature that adds plugins to jdtls declares them as `bundles` (paths in the
-- Java container), and the java pack passes them on.
local container = require("distky.container")

local M = {}

-- The jdtls for a buffer number or a path, and its workspace; nil when none runs.
-- Library classes (jdt:// buffers) have no path, only the jdtls attached to them.
function M.find(where)
	local path = where
	if type(where) == "number" then
		local client = vim.lsp.get_clients({ name = "jdtls", bufnr = where })[1]
		if client and not client:is_stopped() then
			return client, assert(container.workspace(client.config.root_dir))
		end
		path = vim.api.nvim_buf_get_name(where)
	end
	local ws = vim.startswith(path, "/") and container.workspace(path)
	local client = ws and require("distky.container.server").client(ws, "jdtls")
	if client then
		return client, ws
	end
end

-- Run one of jdtls's or its bundles' commands. cb(result), or cb(nil) after
-- reporting an error.
function M.execute(client, command, arguments, cb)
	client:request("workspace/executeCommand", { command = command, arguments = arguments }, function(err, result)
		if err then
			vim.notify(command .. ": " .. err.message, vim.log.levels.ERROR, { title = "jdtls" })
			return cb(nil)
		end
		cb(result)
	end)
end

return M
