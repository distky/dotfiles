-- Relaying between the Spring Boot language server and jdtls
-- (lua/distky/languages/java/spring.lua), against fake clients.
-- Run from the repo root:  nvim --headless -l tests/nvim/spring.lua
---@diagnostic disable: duplicate-set-field -- stand-ins replace real functions
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
-- The runtimepath loader runs before package.path, so put the source tree first
-- or require() finds the deployed ~/.config/nvim copy instead.
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. repo .. "/dot_config/nvim/lua/?/init.lua;" .. package.path

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end

require("distky.container").workspace = function(path)
	local root = path:match("^/work/%w+")
	return root and { id = root, root = root, folders = { root } }
end

local notified = {}
vim.notify = function(message)
	table.insert(notified, message)
end

local clients = {}
local function connect(name, root)
	local client = {
		server_capabilities = { workspaceSymbolProvider = true, documentSymbolProvider = true, hoverProvider = true }, id = #clients + 1, name = name, config = { root_dir = root }, commands = {}, asked = {}, fail = {} }
	function client:is_stopped()
		return self.stopped == true
	end
	function client:request(_, params, cb)
		if self.stopped then
			return false
		end
		table.insert(self.asked, { params.command, params.arguments })
		vim.schedule(function()
			local message = self.fail[params.command]
			cb(message and { message = message } or nil, not message and self.name .. " did " .. params.command or nil)
		end)
		return true
	end
	table.insert(clients, client)
	return client
end
local get_clients, get_client_by_id = vim.lsp.get_clients, vim.lsp.get_client_by_id
vim.lsp.get_clients = function(filter)
	return vim.tbl_filter(function(client)
		return not (filter and filter.name) or client.name == filter.name
	end, clients)
end
vim.lsp.get_client_by_id = function(id)
	return clients[id]
end

local function settle()
	vim.wait(30)
end
local function take(client)
	settle()
	local asked = client.asked
	client.asked = {}
	return asked
end
-- As Neovim does: in a coroutine, answering whenever the handler returns.
local function ask(fn, ...)
	local args, result = { ... }, nil
	coroutine.wrap(function()
		result = { fn(unpack(args)) }
	end)()
	settle()
	return unpack(result or {})
end

local spring = require("distky.languages.java.spring")
local server = spring.server
local LISTEN = "sts.vscode-spring-boot.enableClasspathListening"
local OFF_ON = { { LISTEN, { false } }, { LISTEN, { true } } }

-- Files
local function language(name)
	local buf = vim.fn.bufadd("/work/a/src/main/resources/" .. name)
	return server.takes(buf) and server.get_language_id(buf, "?")
end
for name, want in pairs({
	["application.yml"] = "spring-boot-properties-yaml",
	["application-dev.yaml"] = "spring-boot-properties-yaml",
	["application.properties"] = "spring-boot-properties",
	["application-dev.properties"] = "spring-boot-properties",
	["bootstrap.yml"] = "spring-boot-properties-yaml",
	["compose.yml"] = false,
	["my-application.yml"] = false,
	["messages.properties"] = false,
	["application.json"] = false,
}) do
	check("file: " .. name, language(name), want)
end

-- Who is told to listen, and when
local java_file = vim.fn.bufadd("/work/a/App.java")
vim.bo[java_file].filetype = "java"
local reattached = {}
require("distky.container.server").attach = function(ws)
	table.insert(reattached, ws.root)
end
local START = spring.jdtls_commands["vscode-spring-boot.ls.start"]
local other = connect("spring-boot", "/work/b")
local jdtls = connect("jdtls", "/work/a")
local boot = connect("spring-boot", "/work/a")
server.on_init(boot)
check("waits for jdtls to announce a project", take(boot), {})
check("leaves class lists to jdtls", boot.server_capabilities, {
	workspaceSymbolProvider = false,
	documentSymbolProvider = false,
	hoverProvider = true,
})
check("and Java files, until there is one", server.takes(java_file), false)
check("the announcement is answered", ask(START, nil, { client_id = jdtls.id }), vim.NIL)
check("and starts the listening", take(boot), OFF_ON)
check("not in another workspace", take(other), {})
check("Java files are taken from then on", server.takes(java_file), true)
check("also those already open", reattached, { "/work/a" })
server.on_init(boot)
check("a server started later listens at once", take(boot), OFF_ON)

-- Classpaths
local add, remove = server.handlers["sts/addClasspathListener"], server.handlers["sts/removeClasspathListener"]
local ctx = { client_id = boot.id }
check(
	"a listener is added in jdtls",
	ask(add, nil, { callbackCommandId = "cb1" }, ctx),
	"jdtls did sts.java.addClasspathListener"
)
check("under its id", take(jdtls), { { "sts.java.addClasspathListener", { "cb1" } } })
check("classpaths go back to the server", ask(jdtls.commands.cb1, { "event" }, {}), "spring-boot did cb1")
check("as they came", take(boot), { { "cb1", { "event" } } })
boot.fail.cb1 = "broken"
local result, err = ask(jdtls.commands.cb1, { "event" }, {})
check("an error is passed on", { result, err and err.message }, { nil, "broken" })
ask(remove, nil, { callbackCommandId = "cb1" }, ctx)
check("a removed listener is gone", { jdtls.commands.cb1, take(jdtls)[1][1] }, { nil, "sts.java.removeClasspathListener" })

-- Questions about Java
ask(server.handlers["sts/javaSearchTypes"], nil, { term = "Li" }, ctx)
check("types are searched in jdtls", take(jdtls), { { "sts.java.search.types", { { term = "Li" } } } })

-- Servers that go away
take(boot)
ask(add, nil, { callbackCommandId = "cb2" }, ctx)
boot.stopped = true
check("a classpath for a stopped server is dropped", ask(jdtls.commands.cb2, { "event" }, {}), vim.NIL)
boot.stopped, jdtls.stopped = false, true
check("without jdtls, a question has no answer", ask(server.handlers["sts/javaType"], nil, {}, ctx), vim.NIL)
result, err = ask(add, nil, { callbackCommandId = "cb3" }, ctx)
check("and listening fails", { result, err and err.message }, { nil, "jdtls isn't running" })

local again = connect("jdtls", "/work/a")
server.on_init(boot)
check("a new jdtls hasn't announced yet", take(boot), {})
ask(START, nil, { client_id = again.id })
check("a restarted jdtls is listened to again", take(boot), OFF_ON)

-- Completing a key on a line that already has its separator
for _, case in ipairs({
	{ "server.port=", "", "server.port=" },
	{ "server.port=", "=80", "server.port" },
	{ "server.port=", " = 80", "server.port" },
	{ "server.port=", " # a=b", "server.port=" },
	{ "port: ", ": 80", "port" },
	{ "port: ", "", "port: " },
	{ "level:\n    ", ":", "level" },
	{ "true", "=", "true" },
}) do
	local items = { { textEdit = { newText = case[1] } }, { label = "no edit" } }
	spring.drop_separator(items, case[2])
	check(string.format("%q before %q", case[1], case[2]), items[1].textEdit.newText, case[3])
end

-- What the pickers show
local symbols = require("distky.languages.java.symbols")
for name, want in pairs({
	["@/users/{id} -- GET"] = { "GET", "/users/{id}", "" },
	["@/users/search -- GET,HEAD"] = { "GET,HEAD", "/users/search", "" },
	["@/users -- POST - Accept: text/plain"] = { "POST", "/users", "Accept: text/plain" },
	["@/users -- Accept: text/plain"] = { "ANY", "/users", "Accept: text/plain" },
	["@/any"] = { "ANY", "/any", "" },
}) do
	check("endpoint: " .. name, symbols.parse_endpoint(name), want)
end
for name, want in pairs({
	["@+ 'userService' UserService"] = { "userService", "UserService", "" },
	["@+ 'clock' (@Bean) Clock"] = { "clock", "Clock", "@Bean" },
	["@+ 'app' (@RestController <: @Controller, @Component) App"] = { "app", "App", "@RestController" },
	["@+ 'names' (@Bean) Map<String, List<Integer>>"] = { "names", "Map<String, List<Integer>>", "@Bean" },
}) do
	check("bean: " .. name, symbols.parse_bean(name), want)
end
local function symbol(name, line)
	return { name = name, location = { uri = "file:///p/A.java", range = { start = { line = line, character = 1 } } } }
end
local rows = symbols.rows("endpoints", { symbol("@/b -- GET", 9), symbol("@+ 'x' X", 1), symbol("@/a -- GET", 4) }, { root = "/p", folders = { "/p" } })
check("sorted by path, endpoints only", vim.tbl_map(function(row)
	return { row.columns[2], row.filename, row.lnum, row.col }
end, rows), { { "/a", "/p/A.java", 5, 2 }, { "/b", "/p/A.java", 10, 2 } })

check("one project isn't named", rows[1].project, nil)

local tmp = vim.uv.fs_realpath(vim.fn.fnamemodify(vim.fn.tempname(), ":h"))
local joined = {}
for _, name in ipairs({ "stock", "shop" }) do
	vim.fn.mkdir(tmp .. "/" .. name .. "/src", "p")
	vim.fn.writefile({}, tmp .. "/" .. name .. "/pom.xml")
	local health = symbol("@/health -- GET", 1)
	health.location.uri = vim.uri.from_fname(tmp .. "/" .. name .. "/src/App.java")
	table.insert(joined, health)
end
rows = symbols.rows("endpoints", joined, { root = tmp .. "/shop", folders = { tmp .. "/shop", tmp .. "/stock" } })
check("several are, in order", { rows[1].project, rows[2].project }, { "shop", "stock" })

vim.lsp.get_clients, vim.lsp.get_client_by_id = get_clients, get_client_by_id
print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
