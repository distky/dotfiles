-- Debugging Java: java-debug runs inside jdtls, in the Java container, and starts
-- the app there too. Neovim talks to it through container.connect().
--
-- Written here rather than using nvim-jdtls's jdtls.dap, which connects to a host
-- port, drops classpath entries that don't exist on the host, and resolves every
-- main class in the workspace before offering any.
local container = require("distky.container")
local jdtls = require("distky.languages.java.jdtls")
local tests = require("distky.languages.java.tests")

local JDWP_PORT = 5005
local BUILD_SUCCEEDED = 1 -- jdtls's BuildWorkspaceStatus

local function notify(message, level)
	vim.notify(message, level or vim.log.levels.INFO, { title = "Java debug" })
end

-- The jdtls of the workspace a configuration was made for, whichever buffer is
-- current by now. One without a cwd belongs to the current buffer.
local function find_jdtls(config)
	local client, ws = jdtls.find(config.cwd or vim.api.nvim_get_current_buf())
	if not client then
		notify("jdtls isn't running for this workspace; open one of its Java files first", vim.log.levels.ERROR)
	end
	return client, ws
end

-- KEY=value lines of the project's .env, which Spring services tend to need. Spring
-- logs in color only to a terminal, unless told to; the .env can say otherwise.
local function read_env(dir)
	local env = { SPRING_OUTPUT_ANSI_ENABLED = "always" }
	local file = io.open(vim.fs.joinpath(dir, ".env"))
	for line in file and file:lines() or function() end do
		local key, value = line:match("^%s*([%w_.]+)%s*=%s*(.-)%s*$")
		if key then
			env[key] = value:match('^"(.*)"$') or value:match("^'(.*)'$") or value
		end
	end
	if file then
		file:close()
	end
	return env
end

-- Resolve what a launch needs just before it runs, so it is never stale.
local function enrich(config, on_config)
	if config.javaTest then
		return tests.start(config, assert(container.workspace(config.cwd)), read_env(config.cwd), on_config)
	end
	if config.request ~= "launch" then
		return on_config(config)
	end
	local client = find_jdtls(config)
	if not client then
		return
	end
	-- Launched before jdtls has compiled everything, the app dies at once.
	---@diagnostic disable-next-line: param-type-mismatch -- jdtls's own request, which takes a boolean
	client:request("java/buildWorkspace", false, function(err, status)
		if err or status ~= BUILD_SUCCEEDED then
			notify("The workspace has compile errors; starting anyway", vim.log.levels.WARN)
		end
		jdtls.execute(client, "vscode.java.resolveClasspath", { config.mainClass, config.projectName }, function(paths)
			if not paths then
				return
			end
			on_config(vim.tbl_extend("force", config, {
				modulePaths = paths[1],
				classPaths = paths[2],
				env = vim.tbl_extend("force", read_env(config.cwd), config.env or {}),
			}))
		end)
	end)
end

local M = {
	server = "jdtls",
	bundles = { "/opt/jdtls/java-debug.jar" },
}

function M.refuse(session, request)
	notify("Refused " .. request.command .. " from the container", vim.log.levels.WARN)
	session:response(request, { success = false, message = "not allowed on the host" })
end

-- java-debug's own events. After a save it reports the rebuild, and the new code
-- goes into the running app when the JVM can take it (method bodies, mostly).
local function listen()
	local listeners = require("dap").listeners
	-- The adapter runs next to the project's code, and nvim-dap would run any
	-- command it asks for on the host. It never needs to: the app is in the container.
	listeners.on_session["distky.java"] = function(_, session)
		if session and session.config.type == "java" then
			---@diagnostic disable-next-line: invisible -- nvim-dap has no public way to refuse them
			local reverse_requests = session.handlers.reverse_requests --[[@as table<string, function>]]
			for command in pairs(reverse_requests) do
				reverse_requests[command] = M.refuse
			end
		end
	end
	local before = listeners.before --[[@as table<string, table<string, function>>]]
	before.event_processid["distky.java"] = function() end
	before.event_telemetry["distky.java"] = function() end
	before.event_hotcodereplace["distky.java"] = function(session, body)
		if body.changeType == "BUILD_COMPLETE" then
			session:request("redefineClasses", nil, function(err, result)
				local problem = err and err.message or result and result.errorMessage
				if problem then
					notify("Code not updated in the running app: " .. problem, vim.log.levels.WARN)
				elseif result and #(result.changedClasses or {}) > 0 then
					notify("Updated in the running app: " .. table.concat(result.changedClasses, ", "))
				end
			end)
		elseif body.changeType == "ERROR" or body.changeType == "WARNING" then
			notify(body.message, vim.log.levels.WARN)
		end
	end
end

local function adapter(on_adapter, config)
	local client, ws = find_jdtls(config)
	if not client then
		return
	end
	jdtls.execute(client, "vscode.java.startDebugSession", nil, function(port)
		if not port then
			return
		end
		listen()
		local cmd = container.connect(ws, port)
		on_adapter({
			type = "executable",
			command = cmd[1],
			args = vim.list_slice(cmd, 2),
			enrich_config = enrich,
		})
	end)
end

M.adapters = { java = adapter }

-- The test at the cursor, the main classes of the current file's project, then attaching to an app
-- started with JDWP on JDWP_PORT.
function M.configurations(bufnr)
	local client, ws = jdtls.find(bufnr)
	if not client or not ws then
		return {}
	end
	local project = container.project_dir(ws, vim.api.nvim_buf_get_name(bufnr))

	local configs = {}
	if bufnr == vim.api.nvim_get_current_buf() then
		configs = tests.configurations(bufnr, vim.api.nvim_win_get_cursor(0)[1] - 1, project)
	end

	local co = coroutine.running()
	jdtls.execute(client, "vscode.java.resolveMainClass", nil, function(result)
		coroutine.resume(co, result or {})
	end)
	for _, main in ipairs(coroutine.yield()) do
		local dir = container.project_dir(ws, main.filePath or ws.root)
		if dir == project then
			table.insert(configs, {
				type = "java",
				request = "launch",
				name = "Launch " .. main.mainClass:match("[^.]+$"),
				mainClass = main.mainClass,
				projectName = main.projectName,
				cwd = dir,
				-- a terminal would be opened on the host, where the app isn't
				console = "internalConsole",
			})
		end
	end
	table.insert(configs, {
		type = "java",
		request = "attach",
		name = "Attach to port " .. JDWP_PORT .. " in the container",
		hostName = "127.0.0.1",
		port = JDWP_PORT,
		cwd = project,
	})
	return configs
end

return M
