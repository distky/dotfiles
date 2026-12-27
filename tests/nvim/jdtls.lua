-- Reaching jdtls (lua/distky/languages/java/jdtls.lua), and which one the
-- debugger uses when several workspaces are open.
-- Run from the repo root:  nvim --headless -l tests/nvim/jdtls.lua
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

local container = require("distky.container")
container.workspace = function(path)
	local root = path:match("^/work/%w+")
	return root and { id = root, root = root, folders = { root } }
end

local notified = {}
vim.notify = function(message)
	table.insert(notified, message)
end

-- Two workspaces, each with its jdtls; `a` started first.
local function fake_client(name, root)
	local client = { name = name, config = { root_dir = root }, buffers = {}, asked = {}, replies = {} }
	function client:is_stopped()
		return self.stopped == true
	end
	function client:request(method, params, cb)
		local what = method == "workspace/executeCommand" and params.command or method
		table.insert(self.asked, what)
		local function answer()
			cb(self.fail and { message = self.fail } or nil, self.replies[what])
		end
		if self.later then
			vim.schedule(answer)
		else
			answer()
		end
	end
	return client
end
local other = fake_client("lua_ls", "/work/b")
local a = fake_client("jdtls", "/work/a")
local b = fake_client("jdtls", "/work/b")
local clients = { other, a, b }
local get_clients = vim.lsp.get_clients
vim.lsp.get_clients = function(filter)
	filter = filter or {}
	return vim.tbl_filter(function(client)
		return (not filter.name or client.name == filter.name)
			and (not filter.bufnr or client.buffers[filter.bufnr] == true)
	end, clients)
end

local jdtls = require("distky.languages.java.jdtls")
local function root_for(where)
	local client, ws = jdtls.find(where)
	return client and ws and { client.config.root_dir, ws.root }
end

check("a path gets its workspace's jdtls", root_for("/work/b/src/B.java"), { "/work/b", "/work/b" })
check("so does an unattached buffer", root_for(vim.fn.bufadd("/work/b/application.yml")), { "/work/b", "/work/b" })
local library = vim.fn.bufadd("jdt://contents/x.jar/X.class")
check("a library class nothing is attached to has none", root_for(library), nil)
b.buffers[library] = true
check("a library class gets the jdtls attached to it", root_for(library), { "/work/b", "/work/b" })
check("outside a workspace there is none", root_for("/elsewhere/C.java"), nil)
check("never another workspace's", root_for("/work/c/C.java"), nil)
b.stopped = true
check("nor one that stopped", root_for("/work/b/src/B.java"), nil)
b.stopped = false

b.replies["some.command"] = 42
local result
jdtls.execute(b, "some.command", nil, function(value)
	result = value
end)
check("execute returns the result", result, 42)
b.fail = "boom"
jdtls.execute(b, "some.command", nil, function(value)
	result = value
end)
check("a failed command gives nil and says why", { result, notified }, { nil, { "some.command: boom" } })
b.fail = nil

-- The debugger
local dap = { listeners = { before = vim.defaulttable(), on_session = {} } }
package.loaded.dap = dap
local debugger = require("distky.languages.java.debug")
b.replies["vscode.java.startDebugSession"] = 1234
b.replies["java/buildWorkspace"] = 1
b.replies["vscode.java.resolveClasspath"] = { {}, { "/work/b/classes" } }
b.asked, notified = {}, {}
vim.api.nvim_set_current_buf(vim.fn.bufadd("/work/a/A.java"))
local launched
debugger.adapters.java(function(adapter)
	adapter.enrich_config({ request = "launch", mainClass = "B", cwd = "/work/b" }, function(config)
		launched = config
	end)
end, { request = "launch", mainClass = "B", cwd = "/work/b" })
check("a launch asks its own workspace's jdtls", launched and launched.classPaths, { "/work/b/classes" })
check("and no other", a.asked, {})

-- nvim-dap announces a session before it reads the adapter's first message
local function reverse_requests(type)
	local session = { config = { type = type }, sent = {} }
	session.handlers = { reverse_requests = { runInTerminal = "runs it", startDebugging = "starts it" } }
	function session:response(request, answer)
		table.insert(self.sent, { request.command, answer.success })
	end
	dap.listeners.on_session["distky.java"](nil, session)
	return session.handlers.reverse_requests, session
end
local requests, java_session = reverse_requests("java")
notified = {}
for _, command in ipairs({ "runInTerminal", "startDebugging" }) do
	requests[command](java_session, { command = command })
end
check("the container can't run commands on the host", java_session.sent, {
	{ "runInTerminal", false },
	{ "startDebugging", false },
})
check("other debuggers still can", (reverse_requests("pwa-node")).runInTerminal, "runs it")
notified = {}

debugger.adapters.java(function()
	error("started without jdtls")
end, { request = "launch", mainClass = "C", cwd = "/work/c" })
check("without a jdtls it says so", #notified, 1)

a.replies["vscode.java.resolveMainClass"] = {}
a.later = true -- configurations() yields until the answer comes
local configs
coroutine.wrap(function()
	configs = debugger.configurations(vim.api.nvim_get_current_buf())
end)()
vim.wait(1000, function()
	return configs
end)
check("attaching remembers its workspace too", configs and configs[#configs].cwd, "/work/a")

local server = require("distky.languages.java").servers.jdtls
local params = { workspaceFolders = {} }
server.before_init(params)
local bundles = params.initializationOptions.bundles
check("jdtls loads the debugger's bundle", vim.list_contains(bundles, "/opt/jdtls/java-debug.jar"), true)
check("and Spring's", vim.list_contains(bundles, "/opt/spring/jdtls/jdt-ls-extension.jar"), true)
check("without changing either's list", #bundles, #debugger.bundles + #require("distky.languages.java.spring").bundles)

vim.lsp.get_clients = get_clients -- Neovim stops the real ones on exit
print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
