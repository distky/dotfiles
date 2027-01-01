-- Debugging one Java test or test class: finds it in the buffer, starts it with
-- the project's Maven or Gradle wrapper in the Java container, suspended until
-- the debugger attaches, and sends what it prints to its REPL text.
local container = require("distky.container")

local M = {}

local GRADLE_PORT = 5005 -- fixed by --debug-jvm
local SUREFIRE_DEBUG = "-Dmaven.surefire.debug=-agentlib:jdwp=transport=dt_socket,server=y,suspend=y,address=127.0.0.1:"
local WAITING = "[waiting for the debugger]\n"

-- Arguments: the debug port, WAITING, then the command. Reads the environment
-- from stdin up to an empty line and runs the command. Says WAITING once the port
-- is open: Surefire may hold back the JVM's own "Listening" line, and trying to
-- connect would use up the one connection the JVM accepts. When stdin closes it ends them all, also a test JVM still waiting for a
-- debugger: ending `podman exec` on the host leaves its processes running.
local RUN = [[
exec 2>&1
listening() { grep -qiE "^ *[0-9]+: [0-9a-f]+:$port [0-9a-f]+:0000 0A" /proc/net/tcp /proc/net/tcp6 2>/dev/null; }
port=$(printf %04X "$1") waiting=$2 taken=$1
shift 2
vars=()
while IFS= read -r line && [ -n "$line" ]; do vars+=("$line"); done
if listening; then
  echo "Port $taken in the container is taken; is another test being debugged?"
  exit 1
fi
exec 3<&0
set -m
env "${vars[@]}" "$@" </dev/null 3<&- &
run=$!
{ cat <&3 >/dev/null; kill -TERM -- -$run; sleep 2; kill -KILL -- -$run; } 2>/dev/null &
guard=$!
exec 3<&-
{ until listening; do sleep 0.2; done; printf %s "$waiting"; } &
watch=$!
wait $run
code=$?
kill -KILL -- -$guard -$watch 2>/dev/null
exit $code
]]

local function notify(message, level)
	vim.notify(message, level or vim.log.levels.INFO, { title = "Java test" })
end

local function text_of(node, bufnr)
	return node and vim.treesitter.get_node_text(node, bufnr)
end

local function is_test(method, bufnr)
	for child in method:iter_children() do
		if child:type() == "modifiers" then
			for annotation in child:iter_children() do
				local name = text_of(annotation:field("name")[1], bufnr)
				name = name and name:match("[%w_]+$")
				-- Test, ParameterizedTest, RepeatedTest, TestFactory, TestTemplate
				if name and (name:match("Test$") or name == "TestFactory" or name == "TestTemplate") then
					return true
				end
			end
		end
	end
	return false
end

local function has_tests(node, bufnr)
	for child in node:iter_children() do
		if child:type() == "method_declaration" and is_test(child, bufnr) or has_tests(child, bufnr) then
			return true
		end
	end
	return false
end

-- The tests at a 0-based row: { class = "a.b.Outer$Inner", method = "name" or nil },
-- or nil when the class there has none. Outside any class, the file's first one.
function M.find(bufnr, row)
	local ok, parser = pcall(vim.treesitter.get_parser, bufnr, "java")
	if not ok or not parser then
		return
	end
	local root = parser:parse()[1]:root()
	local package, first
	for child in root:iter_children() do
		if child:type() == "package_declaration" then
			package = text_of(child, bufnr):match("package%s+([%w_.]+)")
		elseif child:type() == "class_declaration" then
			first = first or child
		end
	end

	local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ""
	local column = #line:match("^%s*")
	local node = root:named_descendant_for_range(row, column, row, column)
	local method, class
	local names = {}
	while node do
		if node:type() == "method_declaration" and not class and is_test(node, bufnr) then
			method = text_of(node:field("name")[1], bufnr)
		elseif node:type() == "class_declaration" then
			class = class or node
			table.insert(names, 1, text_of(node:field("name")[1], bufnr))
		end
		node = node:parent()
	end
	if not class and first then
		class = first
		names = { text_of(first:field("name")[1], bufnr) }
	end
	if class and has_tests(class, bufnr) then
		return { class = (package and package .. "." or "") .. table.concat(names, "$"), method = method }
	end
end

-- The debug menu's entries for the tests at the cursor.
function M.configurations(bufnr, row, dir)
	local found = M.find(bufnr, row)
	if not found then
		return {}
	end
	local function entry(label, name, method)
		return {
			type = "java",
			request = "attach",
			name = label .. name,
			hostName = "127.0.0.1",
			cwd = dir,
			javaTest = { class = found.class, method = method },
		}
	end
	local configs = {}
	if found.method then
		table.insert(configs, entry("Debug this test: ", found.method, found.method))
	end
	table.insert(configs, entry("Debug this test class: ", found.class:match("[^.]+$")))
	return configs
end

-- The command that runs a test suspended on a debug port, and the folder to run it in: the one
-- with the wrapper, which in a multi-module project is above the module. Also
-- returns the port, as Gradle doesn't take the one given.
function M.command(ws, dir, test, port)
	local top = dir
	for _, folder in ipairs(ws.folders) do
		if (dir .. "/"):sub(1, #folder + 1) == folder .. "/" then
			top = folder
		end
	end
	local wrapper = vim.fs.find({ "mvnw", "gradlew" }, { path = dir, upward = true, stop = vim.fs.dirname(top) })[1]
	if not wrapper then
		return nil, "No mvnw or gradlew in " .. dir .. " or above it; the container has no Maven or Gradle of its own"
	end
	local base = vim.fs.dirname(wrapper)
	local module = dir ~= base and dir:sub(#base + 2) or nil

	if vim.fs.basename(wrapper) == "gradlew" then
		local prefix = module and ":" .. module:gsub("/", ":") .. ":" or ""
		local name = test.class .. (test.method and "." .. test.method or "")
		-- cleanTest: Gradle skips tests that passed before
		local argv = { "sh", "gradlew", prefix .. "cleanTest", prefix .. "test", "--tests", name, "--debug-jvm" }
		if ws.offline then -- Maven gets it from the container's MAVEN_ARGS
			table.insert(argv, "--offline")
		end
		return argv, base, GRADLE_PORT
	end
	local argv = { "sh", "mvnw", "test", "-Dtest=" .. test.class .. (test.method and "#" .. test.method or "") }
	table.insert(argv, SUREFIRE_DEBUG .. port)
	if module then -- with the modules it needs, which don't have this test
		vim.list_extend(argv, { "-pl", module, "-am", "-Dsurefire.failIfNoSpecifiedTests=false" })
	end
	table.insert(argv, "-Dstyle.color=always") -- otherwise only in a terminal
	return argv, base, port
end

local runs = {} -- run id -> { job, text, session, stopped }

local function append(run, text)
	if run.session then
		require("distky.debug.output").append(run.session, text)
	else
		run.text = run.text .. text
	end
end

local function show_failure(text)
	vim.cmd("botright 15new")
	vim.bo.buftype, vim.bo.bufhidden = "nofile", "wipe"
	require("distky.debug.ansi").fill(0, vim.trim(text))
	vim.bo.modifiable = false
	vim.cmd("normal! G")
end

local function listen()
	local after = require("dap").listeners.after
	after.event_initialized["distky.java_tests"] = function(session)
		local run = runs[session.config.javaTestRun]
		if run then
			run.session = session
			append(run, run.text)
		end
	end
	-- Detaching would let the test run on to its end, database writes included.
	require("distky.debug.sessions").enders.java_tests = function(session)
		local run = runs[session.config.javaTestRun]
		if run and not run.stopped then
			run.stopped = true
			run.job:write(nil)
			return true
		end
	end
end

-- Start the test, and call on_config once it waits for the debugger.
function M.start(config, ws, env, on_config)
	-- random, so that several tests can be debugged at once
	local argv, cwd, port = M.command(ws, config.cwd, config.javaTest, math.random(20000, 29999))
	if not argv then
		return notify(cwd, vim.log.levels.ERROR)
	end
	listen()
	local id = #runs + 1
	local run = { text = "" }
	runs[id] = run
	local waiting = true
	local name = config.name:gsub("^Debug this ", "")
	notify("Starting " .. name)

	local script = vim.list_extend({ "bash", "-c", RUN, "java-test", tostring(port), WAITING }, argv)
	run.job = vim.system(container.command(ws, script, { cwd = cwd }), {
		stdin = true,
		stdout = vim.schedule_wrap(function(_, data)
			if not data then
				return
			end
			append(run, data)
			if waiting and run.text:find(WAITING, 1, true) then
				waiting = false
				on_config(vim.tbl_extend("force", config, { port = port, javaTestRun = id }))
			end
		end),
	}, function(out)
		vim.schedule(function()
			runs[id] = false
			if run.stopped then
				return
			elseif waiting then
				notify(name .. " didn't start", vim.log.levels.ERROR)
				return show_failure(run.text)
			end
			local passed = out.code == 0
			notify(name .. (passed and " passed" or " failed"), passed and nil or vim.log.levels.ERROR)
		end)
	end)
	local lines = {}
	for key, value in pairs(env) do
		table.insert(lines, key .. "=" .. value .. "\n")
	end
	run.job:write(table.concat(lines) .. "\n")
end

return M
