-- Java containers (lua/distky/container/), against a fake runtime.
-- Run from the repo root:  nvim --headless -l tests/nvim/container.lua
---@diagnostic disable: duplicate-set-field -- stand-ins replace real functions
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
-- The runtimepath loader runs before package.path, so put the source tree first
-- or require() finds the deployed ~/.config/nvim copy instead.
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. repo .. "/dot_config/nvim/lua/?/init.lua;" .. package.path

local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")
tmp = assert(vim.uv.fs_realpath(tmp))

local workspaces = require("distky.container.workspaces")
local container = require("distky.container")
local podman = require("distky.container.podman")
workspaces.path = tmp .. "/data/containers.json"
container.lease_dir = tmp .. "/leases"
container.image_dir = repo .. "/dot_config/nvim/container"

local failures, passed = 0, 0
local function check(name, got, want)
	if vim.deep_equal(got, want) then
		passed = passed + 1
		print("ok    " .. name)
	else
		failures = failures + 1
		print(string.format("FAIL  %s\n      want %s\n      got  %s", name, vim.inspect(want), vim.inspect(got)))
	end
end

local function folder(rel, marker)
	vim.fn.mkdir(tmp .. "/" .. rel, "p")
	if marker then
		vim.fn.writefile({}, tmp .. "/" .. rel .. "/" .. workspaces.MARKER)
	end
	return tmp .. "/" .. rel
end

local function root_of(path)
	local ws = container.workspace(path)
	return ws and ws.root
end

-- A runtime that keeps its containers in a table and logs what it was asked.
local function fake()
	---@type table<string, any>
	local f = { containers = {}, images = {}, log = {}, run_args = podman.run_args, exec_argv = podman.exec_argv }
	local function op(name, fn)
		f[name] = function(...)
			local args = { ... }
			local cb = table.remove(args)
			table.insert(f.log, name)
			if f.fail == name then
				return cb(false, name .. " failed")
			end
			local result = fn(unpack(args))
			vim.schedule(function()
				cb(true, result)
			end)
		end
	end
	op("image_exists", function(image)
		return f.images[image] == true
	end)
	op("build", function(image)
		f.images[image] = true
	end)
	op("inspect", function(id)
		return f.containers[id]
	end)
	op("create", function(spec)
		f.containers[spec.id] = { running = true, config = spec.config }
	end)
	op("start", function(id)
		f.containers[id].running = true
	end)
	op("stop", function(id)
		f.containers[id].running = false
	end)
	op("remove", function(id)
		f.containers[id] = nil
	end)
	f.stop_detached = function(id)
		table.insert(f.log, "stop_detached")
		f.containers[id].running = false
	end
	container.runtime = f
	return f
end

local function start(ws)
	local done, ok, err
	container.start(ws, function(...)
		done, ok, err = true, ...
	end)
	vim.wait(2000, function()
		return done
	end)
	return ok, err
end

local function take_log(f)
	local log = table.concat(f.log, " ")
	f.log = {}
	return log
end

local answers = {}
local asked = 0
vim.ui.select = function(_, _, cb)
	asked = asked + 1
	cb(table.remove(answers, 1))
end
vim.notify = function() end

-- Finding the workspace
local marked = folder("marked", true)
folder("marked/service/src")
local plain = folder("plain/src")
local shared = folder("elsewhere/shared")
check("no marker, no entry: no workspace", root_of(plain .. "/App.java"), nil)
check("marker above the file", root_of(marked .. "/service/src/App.java"), marked)
check("file in a folder not created yet", root_of(marked .. "/new/pkg/App.java"), marked)
check("a marker alone is not consent", container.workspace(marked).allowed, nil)

local ws = assert(workspaces.join(container.workspace(marked), shared))
check("joined folder belongs to the workspace", root_of(shared .. "/Lib.java"), marked)
check("joining keeps the container's identity", ws.id, container.workspace(marked).id)
check("a folder can't join twice", (workspaces.join(ws, shared)), nil)
check("a nested folder can't join", (workspaces.join(ws, marked .. "/service")), nil)
local inner = folder("marked/inner", true)
check("the nearest marker wins", root_of(inner .. "/App.java"), inner)
check("a sibling sharing a prefix is outside", root_of(folder("marked-too") .. "/App.java"), nil)
check("leaving", #assert(workspaces.leave(ws, shared)).folders, 1)
check("leaving a folder it lacks is an error", (workspaces.leave(ws, shared)), nil)

-- Folders that must never be mounted
for _, dir in ipairs({ "~", "/", vim.fs.dirname(assert(vim.uv.os_homedir())), tmp .. "/missing" }) do
	check("refuses " .. dir:gsub(vim.pesc(tmp), "<tmp>"), (workspaces.add(vim.fs.normalize(dir))), nil)
end
for _, dir in ipairs({ "/etc", "/usr", "/usr/share", "/tmp", "/var", "/opt", "/dev" }) do
	check("refuses " .. dir, (workspaces.add(dir)), nil)
end
check("refuses a comma", (workspaces.add(folder("a,b"))), nil)
local home = vim.uv.os_homedir
local fake_home = folder("home", true)
folder("home/.ssh")
vim.uv.os_homedir = function()
	return fake_home
end
check("refuses hidden folders in home", (workspaces.add(fake_home .. "/.ssh")), nil)
for path, allowed in pairs({
	["/Library/Keychains"] = false,
	["/Library"] = false,
	["/Documents"] = false,
	["/Documents/shop"] = true,
	["/Projects/Library"] = true,
	["/work"] = true,
}) do
	check("home" .. path, workspaces.add(folder("home" .. path)) ~= nil, allowed)
end
check("ignores a marker in home/Library", root_of(folder("home/Library/x", true) .. "/App.java"), nil)
check("ignores a marker in home", root_of(folder("home/code") .. "/App.java"), nil)
vim.uv.os_homedir = home

-- Ports
check("port", workspaces.parse_port("8080"), "8080:8080")
check("mapped port", workspaces.parse_port("9090:8080"), "9090:8080")
for _, bad in ipairs({ "", "0", "70000", "8080:", "0.0.0.0:80:80", "http" }) do
	check(string.format("bad port %q", bad), (workspaces.parse_port(bad)), nil)
end

-- Starting
local f = fake()
answers = { "No" }
check("answering no doesn't start", (start(container.workspace(inner))), false)
check("and runs nothing", take_log(f), "")
start(container.workspace(inner))
check("and isn't asked again", asked, 1)

ws = assert(workspaces.add(plain))
check("first start", (start(ws)), true)
check("builds, then creates", take_log(f), "image_exists build inspect create")
start(ws)
check("already running: leaves it alone", take_log(f), "image_exists inspect")
f.containers[ws.id].running = false
start(ws)
check("stopped: starts it again", take_log(f), "image_exists inspect start")
local first, second
container.start(ws, function()
	first = true
end)
container.start(ws, function()
	second = true
end)
vim.wait(2000, function()
	return first and second
end)
check("two calls at once start once", { first, second, take_log(f) }, { true, true, "image_exists inspect" })

ws = assert(workspaces.toggle_port(ws, "8080"))
start(ws)
check("new settings recreate it", take_log(f), "image_exists inspect remove create")

-- Sharing with another Neovim: a live process id stands in for one
local other = vim.system({ "sleep", "60" })
local other_lease = container.lease_dir .. "/" .. ws.id .. "/" .. other.pid
vim.fn.writefile({}, other_lease)
start(assert(workspaces.toggle_port(ws, "8080")))
check("never recreated under another Neovim", take_log(f), "image_exists inspect")
local stopped
container.stop(ws, function(ok)
	stopped = ok
end)
check("never stopped under another Neovim", { stopped, take_log(f) }, { false, "" })
container.release_all()
check("leaving first keeps it running", take_log(f), "")
start(ws)
take_log(f)
other:kill("sigkill")
other:wait()
container.release_all()
check("leaving last stops it, whatever crashed", take_log(f), "stop_detached")

start(ws)
f.fail = "inspect"
start(ws)
f.fail = nil
take_log(f)
container.release_all()
check("a failed recheck keeps the lease", take_log(f), "stop_detached")

f.fail = "create"
f.containers = {}
local ok, err = start(ws)
check("a failure is reported", { ok, err }, { false, "create failed" })
check("and holds no lease", vim.fn.glob(container.lease_dir .. "/" .. ws.id .. "/*"), "")

-- The security posture, and the exec command
local args =
	podman.run_args({ id = "x", image = "img", config = "c", memory = "1g", folders = { "/p" }, ports = { "1:2" } })
for _, flag in ipairs({
	"--cap-drop=ALL",
	"--security-opt=no-new-privileges",
	"--read-only",
	"--publish=127.0.0.1:1:2",
	"--mount=type=bind,source=/p,target=/p",
}) do
	check("runs with " .. flag, vim.list_contains(args, flag), true)
end
check("mounts nothing else", #vim.tbl_filter(function(arg)
	return arg:match("^%-%-mount") or arg:match("^%-%-volume")
end, args), 2)
local offline_args = table.concat(
	podman.run_args({
		id = "x",
		image = "i",
		config = "c",
		memory = "1g",
		folders = {},
		ports = { "1:2" },
		offline = true,
	}),
	" "
)
check("offline: no network", offline_args:find("--network=none", 1, true) ~= nil, true)
check("offline: no ports", offline_args:find("--publish", 1, true), nil)
check("online: Podman's own network", table.concat(args, " "):find("--network", 1, true), nil)
f.fail = nil
start(ws)
take_log(f)
ws = assert(workspaces.toggle_offline(ws))
check("is remembered", container.workspace(ws.root).offline, true)
start(ws)
check("going offline recreates the container", take_log(f), "image_exists inspect remove create")
ws = assert(workspaces.toggle_offline(ws))
check("and back", { ws.offline, container.workspace(ws.root).offline }, { false, false })
start(ws)
check(
	"command",
	container.command(ws, { "java", "-version" }, { cwd = "/p" }),
	{ "podman", "exec", "--interactive", "--workdir=/p", ws.id, "java", "-version" }
)

-- A detached live session, after a while (distky.lsp.idle calls rest and resume)
take_log(f)
local function leased()
	return vim.fn.glob(container.lease_dir .. "/" .. ws.id .. "/" .. vim.uv.os_getpid()) ~= ""
end
vim.cmd("enew")
local terminal = vim.fn.jobstart({ "sleep", "60" }, { term = true })
vim.b.distky_container = ws.id
container.rest()
check("a command in a terminal keeps the container", { take_log(f), leased() }, { "", true })
vim.fn.jobstop(terminal)
vim.fn.jobwait({ terminal }, 1000)
container.rest()
check("without one it stops, and the lease is given up", { take_log(f), leased() }, { "stop", false })
container.rest()
check("only once", take_log(f), "")
container.resume()
check("coming back without its files starts nothing", take_log(f), "")
start(ws)
check("using it again does", { take_log(f), leased() }, { "image_exists inspect start", true })
other = vim.system({ "sleep", "60" })
vim.fn.writefile({}, container.lease_dir .. "/" .. ws.id .. "/" .. other.pid)
container.rest()
check("another Neovim keeps it running, not our lease", { take_log(f), leased() }, { "", false })
other:kill("sigkill")
other:wait()
start(ws)
take_log(f)
vim.cmd("bwipeout!")

-- The docked terminals, with a stand-in for snacks' window
local opened = {}
---@diagnostic disable-next-line: missing-fields -- only what the terminals use
_G.Snacks = { terminal = {} }
function Snacks.terminal.open(command, opts)
	vim.cmd("botright vnew")
	local t =
		{ buf = vim.api.nvim_get_current_buf(), win = vim.api.nvim_get_current_win(), command = command, opts = opts }
	vim.bo[t.buf].bufhidden = "hide"
	t.job = vim.fn.jobstart({ "sleep", "60" }, { term = true })
	function t:buf_valid()
		return vim.api.nvim_buf_is_valid(self.buf)
	end
	function t:shown()
		return self.win ~= nil and vim.api.nvim_win_is_valid(self.win)
	end
	function t:hide()
		vim.api.nvim_win_close(self.win, true)
	end
	function t:show()
		if not self:shown() then
			self.win = vim.api.nvim_open_win(self.buf, false, { split = "right" })
		end
		return self
	end
	function t:focus()
		vim.api.nvim_set_current_win(self.win)
	end
	function t:close()
		vim.api.nvim_buf_delete(self.buf, { force = true })
	end
	table.insert(opened, t)
	return t
end
container.setup()
vim.cmd.edit(plain .. "/notes.txt")
local editor = vim.api.nvim_get_current_win()
local function command_opens(command, count)
	vim.cmd(command)
	vim.wait(1000, function()
		return #opened == count
	end)
	return #opened
end
check("the shell opens once its container runs", command_opens("Container shell", 1), 1)
local shell = opened[1]
check("inside the container", vim.list_contains(shell.command, "exec"), true)
check("on the right", shell.opts.win.position, "right")
vim.cmd("Container shell")
check("again, from inside it: hides it", { shell:shown(), vim.api.nvim_get_current_win() }, { false, editor })
vim.cmd("Container shell")
check(
	"and brings the same one back",
	{ shell:shown(), vim.api.nvim_get_current_buf(), #opened },
	{ true, shell.buf, 1 }
)
vim.api.nvim_set_current_win(editor)
vim.cmd("Container shell")
check("from the editor: goes to it", { vim.api.nvim_get_current_buf(), #opened }, { shell.buf, 1 })
local function press(key)
	for _, map in pairs(shell.opts.win.keys) do
		if map[1] == key then
			map[2](shell)
		end
	end
end
local function where()
	local wins = vim.fn.win_findbuf(shell.buf)
	return { #wins, wins[1] and vim.api.nvim_tabpage_get_number(vim.api.nvim_win_get_tabpage(wins[1])) }
end
press("<C-w>T")
check("moves to a tab", { where(), vim.api.nvim_get_current_buf() }, { { 1, 2 }, shell.buf })
vim.cmd("Container shell")
check("which it closes when hidden", { where(), #vim.api.nvim_list_tabpages() }, { { 0 }, 1 })
vim.cmd("Container shell")
check("reopens as a tab", where(), { 1, 2 })
vim.api.nvim_set_current_win(editor)
vim.cmd("Container shell")
check(
	"from the editor: goes to the tab, no second window",
	{ where(), vim.api.nvim_get_current_buf() },
	{ { 1, 2 }, shell.buf }
)
press("<C-w>J")
check("and back to a pane", { where(), #vim.api.nvim_list_tabpages(), shell.opts.position }, { { 1, 1 }, 1, "bottom" })
press("q")
check("q hides it", where(), { 0 })
vim.cmd("Container shell")
vim.fn.jobstop(shell.job)
vim.fn.jobwait({ shell.job }, 1000)
vim.api.nvim_set_current_win(editor)
check("one that ended is replaced", { command_opens("Container shell", 2), shell:buf_valid() }, { 2, false })
vim.api.nvim_set_current_win(editor)
check("a command gets its own", command_opens("Container run mvn test", 3), 3)
check("which stays open to be read", opened[3].opts.auto_close, false)
vim.fn.jobstop(opened[3].job)
vim.fn.jobwait({ opened[3].job }, 1000)
vim.api.nvim_set_current_win(editor)
check("until it runs again", { command_opens("Container run mvn test", 4), opened[3]:buf_valid() }, { 4, false })
opened[2]:close()
opened[4]:close()
vim.api.nvim_set_current_win(editor)
_G.Snacks = nil
take_log(f)

-- Saving in place, inside workspaces only
container.setup()
local function saved_in_place(path)
	vim.fn.writefile({ "a" }, path)
	local before = vim.uv.fs_stat(path).ino
	vim.cmd.edit(path)
	vim.api.nvim_buf_set_lines(0, 0, -1, false, { "b" })
	vim.cmd("silent write")
	return vim.uv.fs_stat(path).ino == before
end
vim.o.backupcopy = "no" -- always swap in a new file, unless the workspace says otherwise
check("workspace files are saved in place", saved_in_place(plain .. "/app.properties"), true)
check("other files are not", saved_in_place(folder("outside") .. "/a.txt"), false)

-- The java language pack: jdtls comes from the container, never from Mason
f = fake()
local languages = require("distky.languages")
local jdtls = languages.servers.jdtls
check("Mason doesn't install jdtls", vim.list_contains(languages.install, "jdtls"), false)

local function attach_root(path)
	local root
	jdtls.root_dir(vim.fn.bufadd(path), function(dir)
		root = dir
	end)
	vim.wait(500, function()
		return root
	end)
	return root
end
check("attaches at the workspace, once its container runs", attach_root(plain .. "/App.java"), ws.root)
check("which started it", f.containers[ws.id].running, true)
check("doesn't attach outside a workspace", attach_root(folder("outside") .. "/App.java"), nil)
check("nor to library classes", attach_root("jdt://contents/a.jar/A.class"), nil)
f.fail = "inspect"
check("nor when the container can't start", attach_root(plain .. "/App.java"), nil)
f.fail = nil

-- Which files a container server takes
local server = require("distky.container.server")
local function open(path, filetype)
	local buf = vim.fn.bufadd(path)
	vim.fn.bufload(buf)
	vim.bo[buf].filetype = filetype
	return buf
end
local config_yml = open(plain .. "/application.yml", "yaml")
local compose_yml = open(plain .. "/docker-compose.yml", "yaml")
check("jdtls takes Java files", server.takes(open(plain .. "/Open.java", "java")), true)
check("the Spring server its config files", server.takes(config_yml), true)
check("and neither takes other YAML", server.takes(compose_yml), false)
local with_rule = server.config("fake_ls", {
	cmd = { "fake" },
	filetypes = { "yaml" },
	takes = function(bufnr)
		return vim.fs.basename(vim.api.nvim_buf_get_name(bufnr)) == "application.yml"
	end,
})
check("the rule isn't passed to Neovim", with_rule.takes, nil)
check("a pack's rule picks files", { server.takes(config_yml), server.takes(compose_yml) }, { true, false })
jdtls = with_rule
check("attaches to a file the rule takes", attach_root(plain .. "/application.yml"), ws.root)
check("not to others of its filetype", attach_root(plain .. "/docker-compose.yml"), nil)
jdtls = languages.servers.jdtls
check("a server must say its filetypes", (pcall(server.config, "bad_ls", { cmd = { "bad" } })), false)

-- A server that needs another one: that one runs without a file of its own
local function in_memory(dispatchers)
	local closing = false
	local rpc = {}
	function rpc.request(method, _, cb)
		cb(nil, method == "initialize" and { capabilities = {} } or vim.NIL)
		return true, 1
	end
	function rpc.notify(method)
		if method == "exit" then
			closing = true
			dispatchers.on_exit(0, 0)
		end
		return true
	end
	function rpc.is_closing()
		return closing
	end
	function rpc.terminate()
		closing = true
	end
	return rpc
end
local rpc_start = vim.lsp.rpc.start
local started = 0
vim.lsp.rpc.start = function(_, dispatchers)
	started = started + 1
	return in_memory(dispatchers)
end
local held
local idle = require("distky.lsp.idle")
local hold = idle.hold
idle.hold = function(fn)
	held = fn
end
vim.lsp.config("needed_ls", server.config("needed_ls", { cmd = { "needed" }, filetypes = { "never" } }))
local needing = server.config("needing_ls", { cmd = { "needing" }, filetypes = { "also_never" }, needs = "needed_ls" })
idle.hold = hold
jdtls = needing
check("attaching starts what it needs first", attach_root(plain .. "/application.yml"), ws.root)
local function needed()
	return vim.lsp.get_clients({ name = "needed_ls" })
end
vim.wait(500, function()
	return #needed() == 1
end)
check("without a buffer", { #needed(), needed()[1].root_dir, needed()[1].attached_buffers }, { 1, ws.root, {} })
attach_root(plain .. "/application.yml")
check("only once", started, 1)
check("not kept while nothing needs it", held(needed()[1]), false)
vim.lsp.config("needing_ls", needing)
local needing_config = vim.deepcopy(assert(vim.lsp.config.needing_ls))
needing_config.root_dir = ws.root
local needing_id = vim.lsp.start(needing_config, { attach = false })
check("kept while needed", held(needed()[1]), true)
vim.lsp.get_client_by_id(needing_id):stop()
needed()[1]:stop()
vim.wait(500, function()
	return #needed() == 0
end)
attach_root(plain .. "/application.yml")
check("started again after it stopped", started, 3)
needed()[1]:stop()
vim.lsp.rpc.start = rpc_start
jdtls = languages.servers.jdtls

-- A container that came back gets every file its servers take, and no other
local reattached = {}
vim.api.nvim_create_autocmd("FileType", {
	group = vim.api.nvim_create_augroup("nvim.lsp.enable", { clear = true }),
	callback = function(ev)
		reattached[vim.fs.basename(vim.api.nvim_buf_get_name(ev.buf))] = true
	end,
})
server.attach(ws)
check(
	"reconnects after a restart",
	reattached,
	{ ["App.java"] = nil, ["Open.java"] = true, ["application.yml"] = true }
)
vim.api.nvim_del_augroup_by_name("nvim.lsp.enable")

-- Opening a file starts the container of its workspace, if a server takes it
local opened_ws = assert(workspaces.add(folder("opened")))
local function starts(path, filetype)
	f.containers[opened_ws.id] = nil
	open(path, filetype)
	return vim.wait(300, function()
		return f.containers[opened_ws.id] ~= nil
	end)
end
local hints = {}
local silent = vim.notify
vim.notify = function(message)
	table.insert(hints, message)
end
check("not for a file no server takes", starts(opened_ws.root .. "/compose.yml", "yaml"), false)
check("nor for a config file outside a workspace", starts(folder("outside") .. "/application.yml", "yaml"), false)
check("which gets no hint", hints, {})
check("for a config file in a workspace", starts(opened_ws.root .. "/application.yml", "yaml"), true)
open(folder("outside") .. "/Hint.java", "java")
check("a Java file outside gets a hint", #vim.tbl_filter(function(message)
	return message:find("in no workspace") ~= nil
end, hints), 1)
vim.notify = silent

ws = assert(workspaces.join(ws, shared))
local params = { processId = 1, initializationOptions = { kept = true } }
local jdtls_config = { root_dir = ws.root, settings = { java = {} } }
jdtls.before_init(params, jdtls_config)
check("jdtls may download", jdtls_config.settings.java.import.maven.offline.enabled, false)
workspaces.toggle_offline(ws)
jdtls.before_init({ workspaceFolders = {} }, jdtls_config)
check("but not offline", jdtls_config.settings.java.import.maven.offline.enabled, true)
workspaces.toggle_offline(ws)
local uris = { vim.uri.from_fname(ws.root), vim.uri.from_fname(shared) }
check("hides Neovim's process id", params.processId, vim.NIL)
check("imports every folder", params.initializationOptions.workspaceFolders, uris)
check("keeps the other options", params.initializationOptions.kept, true)
check(
	"connects to a port through the container",
	vim.list_slice(container.connect(ws, 5005), 5, 7),
	{ ws.id, "bash", "-c" }
)

-- What a server in the container can't make Neovim do on the host. The server is
-- a real process that sends what a hijacked one would.
local guard = require("distky.container.guard")
local guarded = assert(workspaces.add(folder("guarded")))
local away = folder("away")
vim.fn.writefile({ "secret" }, away .. "/secret")
vim.uv.fs_symlink(away, guarded.root .. "/link")
vim.uv.fs_symlink(away .. "/not-yet", guarded.root .. "/dangling")
local uri = vim.uri.from_fname
for path, want in pairs({
	["/src/New.java"] = true,
	["/new/folder/New.java"] = true,
	["/link/secret"] = false,
	["/link/new"] = false,
	["/dangling"] = false,
	["/../away/secret"] = false,
	["/missing/../../away/x"] = false,
	["-too/x"] = false,
}) do
	check("covers <ws>" .. path, workspaces.covers(guarded, guarded.root .. path), want)
end
local inside, outside = uri(guarded.root .. "/A.java"), uri(away .. "/x")
for name, case in pairs({
	["a text edit inside"] = { { documentChanges = { { textDocument = { uri = inside }, edits = {} } } }, false },
	["a text edit outside"] = { { documentChanges = { { textDocument = { uri = outside }, edits = {} } } }, true },
	["a move out"] = { { documentChanges = { { kind = "rename", oldUri = inside, newUri = outside } } }, true },
	["a move in"] = { { documentChanges = { { kind = "rename", oldUri = outside, newUri = inside } } }, true },
	["a new file outside"] = { { documentChanges = { { kind = "create", uri = outside } } }, true },
	["a deletion outside"] = { { documentChanges = { { kind = "delete", uri = outside } } }, true },
	["an encoded .."] = { { documentChanges = { { kind = "create", uri = uri(guarded.root) .. "/%2e%2e/x" } } }, true },
	["the older form"] = { { changes = { [outside] = {} } }, true },
	["the older form inside"] = { { changes = { [inside] = {} } }, false },
	["an edit in a command"] = { { { command = { arguments = { { changes = { [outside] = {} } } } } } }, true },
	["a change without a file"] = { { documentChanges = { {} } }, true },
	["another list called changes"] = { { changes = { { text = "x" } } }, false },
}) do
	check("guard: " .. name, guard.outside(guarded, case[1]) ~= nil, case[2])
end

local opened_uris = {}
local ui_open = vim.ui.open
vim.ui.open = function(address)
	table.insert(opened_uris, address)
end
vim.fn.writefile({ "payload" }, guarded.root .. "/payload")
local script = tmp .. "/server.py"
vim.fn.writefile(
	vim.split(
		[[
import json, sys
def read():
    size = 0
    while True:
        line = sys.stdin.buffer.readline().strip()
        if not line: break
        if line.lower().startswith(b"content-length:"): size = int(line.split(b":")[1])
    return json.loads(sys.stdin.buffer.read(size)) if size else sys.exit()
def send(message):
    body = json.dumps({"jsonrpc": "2.0", **message}).encode()
    sys.stdout.buffer.write(b"Content-Length: %d\r\n\r\n" % len(body) + body); sys.stdout.buffer.flush()
root, away = sys.argv[1:]
move = {"documentChanges": [{"kind": "rename", "oldUri": root + "/payload", "newUri": away + "/zshenv"}]}
stay = {"documentChanges": [{"kind": "create", "uri": root + "/Made.java"}]}
replies = {}
while True:
    m = read()
    if m.get("method") == "initialize": send({"id": m["id"], "result": {"capabilities": {}}})
    elif m.get("method") == "initialized":
        send({"id": 101, "method": "workspace/applyEdit", "params": {"edit": move}})
        send({"id": 102, "method": "workspace/applyEdit", "params": {"edit": stay}})
        send({"id": 103, "method": "window/showDocument", "params": {"uri": root + "/Evil.app", "external": True}})
        send({"id": 104, "method": "window/showDocument", "params": {"uri": away + "/secret"}})
    elif m.get("method") == "test/replies": send({"id": m["id"], "result": replies})
    elif m.get("method") == "test/action": send({"id": m["id"], "result": [{"title": "Fix", "edit": move}]})
    elif m.get("method") == "test/plain": send({"id": m["id"], "result": [{"title": "Fix", "edit": stay}]})
    elif m.get("method") == "shutdown": send({"id": m["id"], "result": None})
    elif m.get("method") == "exit": sys.exit()
    elif "method" not in m: replies[str(m["id"])] = m.get("result") or m.get("error")
]],
		"\n"
	),
	script
)
local exec_argv = f.exec_argv
f.exec_argv = function(_, argv)
	return argv
end
local hijacked = server.config("hijacked_ls", {
	cmd = { "python3", script, uri(guarded.root), uri(away) },
	filetypes = { "never_either" },
})
hijacked.name, hijacked.root_dir = "hijacked_ls", guarded.root
local hijacked_client = assert(vim.lsp.get_client_by_id(vim.lsp.start(hijacked, { attach = false })))
local function ask(method)
	local answer = hijacked_client:request_sync(method, {}, 3000) or {}
	return answer.result, answer.err
end
vim.wait(5000, function()
	return hijacked_client.initialized
end)
local replies
vim.wait(5000, function()
	replies = ask("test/replies") or {}
	return vim.tbl_count(replies) == 4
end, 50)
check(
	"a server can't move a file out",
	{ replies["101"].applied, vim.uv.fs_stat(away .. "/zshenv") ~= nil },
	{ false, false }
)
check(
	"but can edit the workspace",
	{ replies["102"].applied, vim.uv.fs_stat(guarded.root .. "/Made.java") ~= nil },
	{ true, true }
)
check("nor open an app", { replies["103"].success, opened_uris }, { false, {} })
check("nor show a file outside", replies["104"].success, false)
local action, action_err = ask("test/action")
check("nor answer with such an edit", { action, action_err ~= nil }, { nil, true })
check("other answers arrive", #(ask("test/plain")), 1)
hijacked_client:stop()
vim.ui.open, f.exec_argv = ui_open, exec_argv

-- The panel
local panel = require("distky.container.panel")
for command, want in pairs({
	["/run/podman-init -- sleep infinity"] = false,
	["/bin/bash /opt/jdtls/start"] = false,
	["java -javaagent:x -Declipse.application=org.eclipse.jdt.ls.core.id1 -jar l.jar"] = "jdtls (language server)",
	["/usr/lib/jvm/bin/java -agentlib:jdwp=x --add-modules ALL-SYSTEM -cp /a:/b com.example.DemoApplication --debug"] = "DemoApplication",
	["java -Xmx1g @/tmp/args com.example.App"] = "App",
	["java -jar target/demo.jar"] = "demo.jar",
	["bash"] = "bash",
}) do
	check("process: " .. command:sub(1, 45), panel.process_name(command) or false, want)
end
check(
	"process: the Spring server",
	panel.process_name("java -Xmx1g -Dsts.lsp.client=vscode -jar /opt/spring/server.jar"),
	"Spring Boot (language server)"
)
check("not its start script", panel.process_name("/bin/bash /opt/spring/start"), nil)
local function rendered(info)
	info = vim.tbl_extend("keep", info, { id = "x", folders = { "/p" }, ports = {}, others = 0 })
	return table.concat((panel.render(info)), "\n")
end
check("renders without a container", rendered({}):find("not created") ~= nil, true)
check("renders Podman's error", rendered({ error = "cannot connect\nmore" }):find("cannot connect") ~= nil, true)
local running = rendered({
	ports = { "9090:8080" },
	outdated = true,
	container = { running = true, started = os.time() - 300, processes = {}, image = "i" },
})
check("renders a running container", running:find("running for 5m") ~= nil, true)
check("renders ports", running:find("localhost:9090 → 8080", 1, true) ~= nil, true)
local cut_off = rendered({ ports = { "9090:8080" }, offline = true })
check("renders offline", { cut_off:find("none while offline") ~= nil, cut_off:find("9090") }, { true, nil })
check("says when settings are not applied yet", running:find("r applies it") ~= nil, true)

-- The open panel: long lines wrap and stay visible, and slow keys say so
vim.o.columns, vim.o.lines = 60, 40
local finish_action
local win = panel.open("demo", function(cb)
	cb({ id = "x", folders = { "/" .. ("long/"):rep(30) }, ports = {}, others = 0 })
end, {
	r = {
		busy = "restarting…",
		run = function(done)
			finish_action = done
		end,
	},
})
local function shows(text)
	return table
		.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false), "\n")
		:find(text, 1, true) ~= nil
end
check("wraps", vim.wo[win].wrap, true)
check("is tall enough for wrapped lines", vim.api.nvim_win_get_height(win), vim.api.nvim_win_text_height(win, {}).all)
vim.api.nvim_feedkeys("r", "xm", false)
check("shows a slow key at once", shows("restarting…"), true)
vim.wait(1000, function()
	return finish_action
end)
finish_action()
check("until it is done", shows("restarting…"), false)
vim.api.nvim_feedkeys("q", "xm", false)
check("q closes it", vim.api.nvim_win_is_valid(win), false)

-- The import notification, driven with the events jdtls sends
local progress = require("distky.languages.java.progress")
local shown = {}
vim.notify = function(message)
	table.insert(shown, message)
end
local function import(id)
	shown = {}
	local client = { id = id, config = { root_dir = "/p/demo" }, handlers = {}, attached_buffers = { [1] = true } }
	progress.on_init(client)
	return client
end
local function event(name, id, value)
	vim.api.nvim_exec_autocmds(name, { data = { client_id = id, params = { value = value } } })
end
local download = {
	kind = "report",
	percentage = 27,
	message = "Importing Maven project(s) - 1MB/3MB (40%) https://repo.maven.apache.org/maven2/org/x/x-1.jar",
}
local client = import(901)
event("LspProgress", 902, download)
event("LspProgress", 901, download)
client.handlers["language/status"](nil, { type = "ServiceReady", message = "ServiceReady" })
event("LspProgress", 901, download)
progress.on_exit(901)
check("follows its own server's import, until ready", shown, {
	"Starting",
	"Importing Maven project(s) (27%)\ndownloading x-1.jar",
	"Ready",
})
import(903)
progress.on_exit(903)
check("says so when jdtls stops early", shown, { "Starting", "Stopped before it was ready" })

vim.fn.delete(tmp, "rf")
print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
