-- Run by java_update.py inside a throwaway copy of java_verify_project, with this
-- repo's config: does the image do everything the config relies on? Exits with 1
-- when something doesn't work.
local project = vim.env.JAVA_VERIFY_PROJECT
local MINUTE = 60 * 1000

local problems = {}
vim.notify = function(message, level)
	if level and level >= vim.log.levels.WARN then
		table.insert(problems, message)
	end
end

local failed = false
local function check(name, ok, detail)
	failed = failed or not ok
	io.stdout:write((ok and "  ok    " or "  FAIL  ") .. name .. (ok and "" or ": " .. tostring(detail)) .. "\n")
	return ok
end

local function finish()
	for _, problem in ipairs(failed and problems or {}) do
		io.stdout:write("  said: " .. problem .. "\n")
	end
	vim.cmd(failed and "cquit 1" or "qall!")
end

local function main()
	local container = require("distky.container")
	local ws = assert(require("distky.container.workspaces").add(project))
	local jdtls_access = require("distky.languages.java.jdtls")
	local servers = require("distky.container.server")
	local symbols = require("distky.languages.java.symbols")

	local function open(path)
		vim.cmd.edit(vim.fs.joinpath(project, path))
		return vim.api.nvim_get_current_buf()
	end
	local function request(client, method, params, buf)
		local answer = client and client:request_sync(method, params, 20000, buf)
		return answer and answer.result
	end
	local function errors(buf)
		return vim.tbl_map(function(diagnostic)
			return diagnostic.message
		end, vim.diagnostic.get(buf, { severity = vim.diagnostic.severity.ERROR }))
	end

	local broken = open("src/main/java/check/Broken.java")
	local app = open("src/main/java/check/App.java")
	vim.wait(2 * MINUTE, function()
		return jdtls_access.find(app) ~= nil
	end, 200)
	local jdtls = jdtls_access.find(app)
	if not check("jdtls starts", jdtls ~= nil, "not running after two minutes") then
		return
	end

	vim.wait(6 * MINUTE, function()
		return #errors(broken) > 0 and servers.client(ws, "spring-boot") ~= nil
	end, 500)
	check("jdtls reports a mistake", #errors(broken) > 0, "no error in Broken.java")
	check("jdtls understands Lombok", #errors(app) == 0, table.concat(errors(app), "; "))

	local port, main_class
	jdtls_access.execute(jdtls, "vscode.java.startDebugSession", nil, function(result)
		port = result or false
	end)
	jdtls_access.execute(jdtls, "vscode.java.resolveMainClass", nil, function(result)
		main_class = result and result[1] and result[1].mainClass or false
	end)
	vim.wait(MINUTE, function()
		return port ~= nil and main_class ~= nil
	end)
	check("java-debug starts", type(port) == "number", port)
	check("java-debug finds the main class", main_class == "check.App", main_class)

	local spring = servers.client(ws, "spring-boot")
	if not check("the Spring server starts, told by jdtls", spring ~= nil, "not running") then
		return
	end
	local rows = {}
	vim.wait(2 * MINUTE, function()
		rows = symbols.rows("endpoints", request(spring, "workspace/symbol", { query = "@/" }) or {}, ws)
		return #rows > 0
	end, 1000)
	check(
		"endpoints are listed",
		rows[1] and rows[1].columns[1] == "GET" and rows[1].columns[2] == "/hello",
		vim.inspect(rows)
	)

	local config = open("src/main/resources/application.properties")
	local item
	vim.wait(2 * MINUTE, function()
		local result = spring.attached_buffers[config]
			and request(spring, "textDocument/completion", {
				textDocument = { uri = vim.uri_from_bufnr(config) },
				position = { line = 0, character = 9 },
			}, config)
		for _, found in ipairs(result and (result.items or result) or {}) do
			if found.label == "server.port" then
				item = found
			end
		end
		return item ~= nil
	end, 1000)
	check("properties complete", item and item.textEdit.newText == "server.port=", vim.inspect(item))
	-- A command here is what used to double the "=".
	check("with one separator", item and item.command == nil, item and vim.inspect(item.command))

	local function stop()
		local stopped
		container.stop(ws, function(ok, err)
			stopped = ok or err
		end)
		vim.wait(MINUTE, function()
			return stopped ~= nil
		end)
		return stopped
	end
	-- Whether something in the container can reach the package repository.
	local function reaches_network()
		local script = "timeout 10 bash -c 'exec 3<>/dev/tcp/repo.maven.apache.org/443'"
		return vim.system(container.command(ws, { "bash", "-c", script })):wait().code == 0
	end
	check("the network is on", reaches_network(), "no connection")
	local stopped = stop()
	check("the container stops", stopped == true, stopped)

	-- Offline, with what the import above has cached
	ws = assert(require("distky.container.workspaces").toggle_offline(ws))
	local restarted
	container.start(ws, function(ok, err)
		restarted = ok or err
		servers.attach(ws)
	end)
	vim.wait(2 * MINUTE, function()
		return restarted ~= nil
	end)
	if not check("it starts offline", restarted == true, restarted) then
		return
	end
	check("the network is off", not reaches_network(), "it still connects")
	vim.diagnostic.reset()
	vim.wait(4 * MINUTE, function()
		return #errors(broken) > 0 and servers.client(ws, "spring-boot") ~= nil
	end, 500)
	check("jdtls works offline", #errors(broken) > 0 and #errors(app) == 0, table.concat(errors(app), "; "))
	check("the Spring server too", servers.client(ws, "spring-boot") ~= nil, "not running")
	stop()
end

vim.schedule(function()
	local ok, err = xpcall(main, debug.traceback)
	if not ok then
		check("the test itself runs", false, err)
	end
	finish()
end)
