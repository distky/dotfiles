-- The Spring Boot language server, in the Java container: completion, checks and
-- hover for application*.yml, .yaml and .properties, and what it adds to jdtls in
-- the Java files of Spring Boot projects.
--
-- That server knows no projects itself. Its plugins inside jdtls do, and the two
-- can only talk through their client, so this relays between them:
--   1. jdtls announces, once, that it has imported a Spring Boot project
--   2. we tell the Spring server to listen; it asks jdtls for classpaths
--   3. jdtls sends every classpath and later change to a callback, passed on
-- Only the server and jdtls of the same workspace are ever connected.
--
-- Written here rather than using spring-boot.nvim, which connects the first of
-- each it finds and looks for the server on the host.
local container = require("distky.container")
local servers = require("distky.container.server")
local jdtls_access = require("distky.languages.java.jdtls")
local symbols = require("distky.languages.java.symbols")

local NAME = "spring-boot"
local LISTEN = "sts.vscode-spring-boot.enableClasspathListening"

local M = {
	-- The Spring plugins for jdtls: what the VS Code extension's package.json
	-- lists as javaExtensions.
	bundles = {
		"/opt/spring/jdtls/io.projectreactor.reactor-core.jar",
		"/opt/spring/jdtls/org.reactivestreams.reactive-streams.jar",
		"/opt/spring/jdtls/jdt-ls-commons.jar",
		"/opt/spring/jdtls/jdt-ls-extension.jar",
		"/opt/spring/jdtls/sts-gradle-tooling.jar",
	},
}

local announced = {} -- id of a jdtls that has a Spring Boot project -> true

-- Run a command on a server and wait for it; for coroutines, which Neovim runs
-- request handlers in. Returns what such a handler does: result, error.
local function call(client, command, arguments)
	local co = coroutine.running()
	local sent = client:request("workspace/executeCommand", { command = command, arguments = arguments }, function(err, result)
		coroutine.resume(co, err, result)
	end)
	local err, result = { message = client.name .. " has stopped" }, nil
	if sent then
		err, result = coroutine.yield()
	end
	if err then
		return nil, vim.lsp.rpc_response_error(vim.lsp.protocol.ErrorCodes.InternalError, err.message)
	end
	return result == nil and vim.NIL or result
end

-- The other server of the workspace a client belongs to.
local function peer(client, name)
	local ws = container.workspace(client.config.root_dir)
	return ws and servers.client(ws, name)
end

local function listen(spring, jdtls)
	coroutine.wrap(function()
		-- Off first: a server still listening to a jdtls that is gone ignores "on".
		call(spring, LISTEN, { false })
		local _, err = call(spring, LISTEN, { true })
		if err and not spring:is_stopped() and not jdtls:is_stopped() then
			vim.notify("No project properties: " .. err.message, vim.log.levels.ERROR, { title = "Spring Boot" })
		end
	end)()
end

-- What the plugins in jdtls ask of their client: command -> function(arguments, ctx).
M.jdtls_commands = {
	["vscode-spring-boot.ls.start"] = function(_, ctx)
		announced[ctx.client_id] = true
		local jdtls = vim.lsp.get_client_by_id(ctx.client_id)
		local spring = jdtls and peer(jdtls, NAME)
		if spring then
			listen(spring, jdtls)
		end
		if jdtls then
			servers.attach(container.workspace(jdtls.config.root_dir)) -- its Java files are taken from now on
		end
		return vim.NIL
	end,
	["vscode-spring-boot.ls.stop"] = function(_, ctx)
		announced[ctx.client_id] = nil
		return vim.NIL
	end,
}

-- Handler for a request that the plugins in jdtls answer.
local function ask_jdtls(command)
	return function(_, params, ctx)
		local jdtls = peer(assert(vim.lsp.get_client_by_id(ctx.client_id)), "jdtls")
		if not jdtls then
			return vim.NIL
		end
		return call(jdtls, command, { params })
	end
end

local handlers = {
	["sts/addClasspathListener"] = function(_, params, ctx)
		local spring = assert(vim.lsp.get_client_by_id(ctx.client_id))
		local jdtls = peer(spring, "jdtls")
		if not jdtls then
			return nil, vim.lsp.rpc_response_error(vim.lsp.protocol.ErrorCodes.InternalError, "jdtls isn't running")
		end
		local id = params.callbackCommandId
		-- Neovim's type leaves out that a command's result is the answer to jdtls
		local commands = jdtls.commands --[[@as table<string, function>]]
		commands[id] = function(arguments)
			if spring:is_stopped() then
				return vim.NIL
			end
			return call(spring, id, arguments)
		end
		return call(jdtls, "sts.java.addClasspathListener", { id })
	end,
	["sts/removeClasspathListener"] = function(_, params, ctx)
		local jdtls = peer(assert(vim.lsp.get_client_by_id(ctx.client_id)), "jdtls")
		if not jdtls then
			return vim.NIL
		end
		jdtls.commands[params.callbackCommandId] = nil
		return call(jdtls, "sts.java.removeClasspathListener", { params.callbackCommandId })
	end,
	["sts/highlight"] = function() end,
	["sts/moveCursor"] = function()
		return { applied = false }
	end,
}
for method, command in pairs({
	["sts/javaType"] = "sts.java.type",
	["sts/javadoc"] = "sts.java.javadoc",
	["sts/javadocHoverLink"] = "sts.java.javadocHoverLink",
	["sts/javaLocation"] = "sts.java.location",
	["sts/javaSearchTypes"] = "sts.java.search.types",
	["sts/javaSearchPackages"] = "sts.java.search.packages",
	["sts/javaSubTypes"] = "sts.java.hierarchy.subtypes",
	["sts/javaSuperTypes"] = "sts.java.hierarchy.supertypes",
	["sts/javaCodeComplete"] = "sts.java.code.completions",
	["sts/project/gav"] = "sts.project.gav",
}) do
	handlers[method] = ask_jdtls(command)
end

-- What the server calls the files it takes, or nil for any other file.
local function language_of(bufnr)
	local name = vim.fs.basename(vim.api.nvim_buf_get_name(bufnr))
	local extension = (name:match("^application.*%.(%w+)$") or name:match("^bootstrap.*%.(%w+)$"))
	if extension == "yml" or extension == "yaml" then
		return "spring-boot-properties-yaml"
	elseif extension == "properties" then
		return "spring-boot-properties"
	end
end

---Whether the buffer is one of Spring Boot's configuration files.
function M.is_properties(bufnr)
	return language_of(bufnr) ~= nil
end

-- The server ends a completed key with "=" or ":" without looking at what follows
-- the cursor. Drop it where the line already has one: "server.po|=80".
function M.drop_separator(items, rest)
	local separator = rest:match("^%s*([=:])")
	for _, item in ipairs(separator and items or {}) do
		local edit = item.textEdit
		if edit and edit.newText then
			edit.newText = edit.newText:gsub(separator .. "%s*$", "")
		end
	end
end

local function fix_completions(client)
	local request = client.request
	client.request = function(self, method, params, handler, bufnr)
		if method == "textDocument/completion" and handler then
			local buf, position = vim.uri.to_buf(params.textDocument.uri), params.position
			if language_of(buf) then
				local line = vim.api.nvim_buf_get_lines(buf, position.line, position.line + 1, false)[1] or ""
				local rest = line:sub(vim.str_byteindex(line, self.offset_encoding, position.character, false) + 1)
				local answer = handler
				handler = function(err, result, ...)
					if result then
						M.drop_separator(result.items or result, rest)
					end
					return answer(err, result, ...)
				end
			end
		end
		return request(self, method, params, handler, bufnr)
	end
end

-- The java pack's entry for the server.
M.server = {
	install = "container",
	cmd = { "/opt/spring/start" },
	filetypes = { "java", "yaml", "jproperties" },
	needs = "jdtls",
	-- Java files only once jdtls has found Spring Boot in the workspace, so other
	-- Java projects don't pay for a second server.
	takes = function(bufnr)
		if vim.bo[bufnr].filetype == "java" then
			local jdtls = jdtls_access.find(bufnr)
			return jdtls ~= nil and announced[jdtls.id] == true
		end
		return language_of(bufnr) ~= nil
	end,
	get_language_id = function(bufnr, filetype)
		return language_of(bufnr) or filetype
	end,
	before_init = function(params)
		params.initializationOptions = {
			enableJdtClasspath = false, -- not before jdtls has announced a project
			workspaceFolders = vim.tbl_map(function(folder)
				return folder.uri
			end, params.workspaceFolders),
		}
	end,
	on_attach = symbols.set_keymaps,
	on_init = function(client)
		-- It lists classes as beans, next to jdtls's own entry for them. The pickers
		-- in symbols.lua ask it directly instead.
		client.server_capabilities.documentSymbolProvider = false
		client.server_capabilities.workspaceSymbolProvider = false
		fix_completions(client)
		local jdtls = peer(client, "jdtls")
		if jdtls and announced[jdtls.id] then
			listen(client, jdtls)
		end
	end,
	handlers = handlers,
}

return M
