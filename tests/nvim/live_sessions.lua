-- Live sessions (lua/distky/live_sessions.lua), with real Neovims: each runs in a
-- terminal of this one, so connecting and detaching move a real terminal UI.
-- Run from the repo root:  nvim --headless -l tests/nvim/live_sessions.lua
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
-- The runtimepath loader runs before package.path, so put the source tree first
-- or require() finds the deployed ~/.config/nvim copy instead.
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. package.path

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end

-- A socket's path has a length limit, which the usual temporary folder comes close to.
local tmp = assert(vim.uv.fs_realpath(assert(vim.uv.fs_mkdtemp("/tmp/live-XXXXXX")))) --[[@as string]]
local dir = tmp .. "/state/nvim/live-sessions" -- where nvl looks, given XDG_STATE_HOME
local live = require("distky.live_sessions")
live.dir = dir

local init = tmp .. "/init.lua"
vim.fn.writefile(
	vim.split(
		([[
vim.opt.rtp:prepend(%q)
vim.o.swapfile = false
notes, asked, answer = {}, {}, "Cancel"
vim.notify = function(message) table.insert(notes, message) end
vim.ui.select = function(items, opts, cb)
	table.insert(asked, opts.prompt)
	for _, item in ipairs(items) do
		if (opts.format_item or tostring)(item) == answer then return cb(item) end
	end
	cb(nil)
end
live = require("distky.live_sessions")
live.dir = %q
live.setup()
]]):format(repo .. "/dot_config/nvim", dir),
		"\n"
	),
	init
)

local count = 0
local jobs = {}
-- Open Neovim in a folder of its own terminal. `ask` runs Lua in it; `job` is the
-- terminal's, which ends when the UI is back at the shell.
local function open(folder)
	count = count + 1
	vim.fn.mkdir(tmp .. "/" .. folder, "p")
	local nvim = { addr = tmp .. "/" .. count .. ".sock" }
	vim.cmd("enew")
	nvim.job = vim.fn.jobstart(
		{ vim.v.progpath, "--clean", "--listen", nvim.addr, "--cmd", "luafile " .. init },
		{ term = true, cwd = tmp .. "/" .. folder }
	)
	table.insert(jobs, nvim.job)
	function nvim.ask(code)
		local ok, channel = pcall(vim.fn.sockconnect, "pipe", nvim.addr, { rpc = true })
		if not ok or channel == 0 then
			return "gone"
		end
		local answered, result = pcall(vim.rpcrequest, channel, "nvim_exec_lua", code, {})
		pcall(vim.fn.chanclose, channel)
		return answered and result or "gone"
	end
	function nvim.uis()
		return nvim.ask("return #vim.api.nvim_list_uis()")
	end
	vim.wait(5000, function()
		return nvim.ask("return live ~= nil and vim.v.vim_did_enter == 1 and #vim.api.nvim_list_uis() == 1") == true
	end, 50)
	return nvim
end
local function becomes(get, want)
	vim.wait(5000, function()
		return vim.deep_equal(get(), want)
	end, 50)
	return get()
end
local function ended(nvim)
	return function()
		return nvim.ask("return true") == "gone"
	end
end
local function at_shell(nvim)
	return function()
		return vim.fn.jobwait({ nvim.job }, 0)[1] ~= -1
	end
end
local function names()
	local result
	live.snapshot(function(info)
		result = vim.tbl_map(function(session)
			return session.name
		end, info.sessions)
		table.sort(result)
	end)
	vim.wait(3000, function()
		return result
	end)
	return result
end
-- What pressing Enter on a session in the panel does
local function switch(nvim, name)
	nvim.ask(([[
		live.open()
		vim.wait(1000, function() return vim.fn.search("%s") > 0 end)
		vim.api.nvim_exec_autocmds("CursorMoved", { buffer = 0 })
	]]):format(name))
	vim.fn.chansend(nvim.job, "\r") -- typed: Neovim moves the UI that the last key came from
end

-- Keeping one
local a = open("alpha")
check("nothing is live by itself", names(), {})
a.ask("live.detach()")
check("an ordinary one doesn't detach", { a.uis(), #a.ask("return notes") }, { 1, 1 })
a.ask("live.attach()")
check("wa makes it live", names(), { "alpha" })
check("only you can reach its socket", vim.uv.fs_stat(dir).mode % 512, tonumber("700", 8))
a.ask("vim.cmd.cd('/')")
check(":cd doesn't rename it", names(), { "alpha" })
a.ask("vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'unsaved' })")

-- Leaving and coming back
a.ask("vim.schedule(live.detach)")
check("detaching goes back to the shell", becomes(at_shell(a), true), true)
check("and leaves it running", { a.uis(), names() }, { 0, { "alpha" } })

local again = open("alpha")
check("the folder says it has one", (again.ask("return notes[1]") or ""):find("alpha has a live session") ~= nil, true)
again.ask("live.attach()")
check("wa attaches to it", becomes(a.uis, 1), 1)
check("with its unsaved text", a.ask("return vim.fn.getline(1)"), "unsaved")
check("the ordinary one, with nothing to lose, closed", becomes(ended(again), true), true)

-- From the shell, without opening Neovim first
local function nvl(name)
	vim.cmd("enew")
	local shell = { buf = vim.api.nvim_get_current_buf() }
	shell.job = vim.fn.jobstart({ "sh", "-c", ". ./bling.sh; nvl " .. name }, {
		term = true,
		cwd = repo,
		env = { XDG_STATE_HOME = tmp .. "/state", XDG_CONFIG_HOME = repo .. "/dot_config", BLING_SOURCED = "0" },
		on_exit = function(_, code)
			shell.code = code
		end,
	})
	table.insert(jobs, shell.job)
	return shell
end
if vim.fn.executable("fzf") == 1 then
	local shell = nvl("alph")
	check("nvl with a name attaches", becomes(a.uis, 2), 2)
	vim.fn.chansend(shell.job, ":lua live.detach()\r")
	check(
		"detaching comes back to the shell",
		becomes(function()
			return shell.code
		end, 0),
		0
	)
	check("and leaves the session and its other window", a.uis(), 1)

	shell = nvl("")
	local function screen()
		return table.concat(vim.api.nvim_buf_get_lines(shell.buf, 0, -1, false), "\n")
	end
	becomes(function()
		return screen():find("alpha", 1, true) ~= nil
	end, true)
	check(
		"nvl alone shows them, even a single one",
		{ screen():find("open in 1 window", 1, true) ~= nil, a.uis() },
		{ true, 1 }
	)
	check("but not their sockets", screen():find(".sock", 1, true), nil)
	vim.fn.chansend(shell.job, "\r")
	check("Enter attaches", becomes(a.uis, 2), 2)
	vim.fn.chansend(shell.job, ":lua live.detach()\r")
	becomes(function()
		return shell.code
	end, 0)
else
	print("skip  nvl: no fzf")
end

-- Switching between two
local b = open("beta")
b.ask("live.attach()")
check("both are listed", names(), { "alpha", "beta" })
switch(b, "alpha")
check("Enter switches", becomes(a.uis, 2), 2)
check("and the one left goes on", b.uis(), 0)
local connected
live.snapshot(function(info)
	connected = {}
	for _, session in ipairs(info.sessions) do
		connected[session.name] = session.status.uis
	end
end)
vim.wait(3000, function()
	return connected
end)
check("the panel knows how many windows each has", connected, { alpha = 2, beta = 0 })

-- Leaving an ordinary one with something to lose
local c = open("gamma")
c.ask("vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'mine' })")
switch(c, "beta")
becomes(function()
	return #c.ask("return asked")
end, 1)
check("asks before it loses edits", c.ask("return asked"), { "This Neovim has 1 unsaved file:" })
check("Cancel stays", { c.uis(), names() }, { 1, { "alpha", "beta" } })
c.ask("answer = 'Keep it as a live session'")
switch(c, "beta")
check("keeping it switches", becomes(b.uis, 1), 1)
check("and keeps the edits", { names(), c.ask("return vim.fn.getline(1)") }, { { "alpha", "beta", "gamma" }, "mine" })

-- One per folder
local d = open("gamma")
d.ask("vim.cmd('edit new.txt'); vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'kept' })")
d.ask("answer = 'Keep it as a live session'; live.attach()")
check("a second one in the folder can't be kept", { d.uis(), #names() }, { 1, 3 })
d.ask("answer = 'Save all and leave'; live.attach()")
check("but can save and leave", becomes(c.uis, 1), 1)
check("which saves", vim.fn.readfile(tmp .. "/gamma/new.txt"), { "kept" })
check("and closes", becomes(ended(d), true), true)

-- Not into itself
local nested = a.ask([[
	vim.env.NVIM = nil
	return vim.v.servername
]])
local e = open("alpha")
e.ask(("vim.env.NVIM = %q; notes = {}; live.attach()"):format(nested))
check("a Neovim inside a session doesn't attach to it", {
	e.uis(),
	(e.ask("return notes[1]") or ""):find("runs in a terminal") ~= nil,
}, { 1, true })
e.ask("vim.schedule(function() vim.cmd('qall!') end)")

-- Stopping from the panel of another
local f = open("delta")
local function stop(name, choice)
	f.ask(([[
		asked, answer = {}, %q
		live.open()
		vim.wait(1000, function() return vim.fn.search(%q) > 0 end)
		vim.api.nvim_exec_autocmds("CursorMoved", { buffer = 0 })
	]]):format(choice, name))
	vim.fn.chansend(f.job, "x")
	becomes(function()
		return #f.ask("return asked")
	end, 1)
	local prompt = f.ask("return asked[1]")
	f.ask("vim.wait(300); vim.cmd('silent! close')")
	return prompt
end
check("stopping asks too", stop("gamma", "Cancel"), "gamma has 1 unsaved file:")
check("Cancel keeps it", names(), { "alpha", "beta", "gamma" })
stop("gamma", "Save all and stop it")
check("a file without a name can't be saved, so it goes on", names(), { "alpha", "beta", "gamma" })
stop("gamma", "Discard the edits and stop it")
check("discarding stops it", becomes(ended(c), true), true)
check("and it is no longer listed", becomes(names, { "alpha", "beta" }), { "alpha", "beta" })

-- A session waiting at a prompt
b.ask("vim.defer_fn(function() vim.fn.getchar() end, 10)")
vim.wait(100)
local before = vim.uv.hrtime()
check("one that doesn't answer is still listed", names(), { "alpha", "beta" })
check("without holding up the list", (vim.uv.hrtime() - before) / 1e9 < 2, true)
local channel = vim.fn.sockconnect("pipe", b.addr, { rpc = true })
vim.rpcrequest(channel, "nvim_input", "x")

-- :restart, quitting, a crash
local g = open("epsilon")
g.ask("live.attach()")
local record = vim.fn.glob(dir .. "/" .. vim.fn.sha256(tmp .. "/epsilon"):sub(1, 12) .. ".json")
local function pid()
	local ok, lines = pcall(vim.fn.readfile, record)
	local decoded, data = pcall(vim.json.decode, ok and lines[1] or "")
	return decoded and not data.restarting and data.pid or nil
end
local old_pid = pid()
vim.fn.chansend(g.job, ":restart\r")
local new_pid
vim.wait(5000, function()
	new_pid = pid()
	return new_pid ~= nil and new_pid ~= old_pid
end, 50)
check(":restart keeps it live", new_pid ~= nil and new_pid ~= old_pid, true)
check("and listed", names(), { "alpha", "beta", "epsilon" })
vim.wait(500)
vim.fn.chansend(g.job, ":qa!\r")
check(":qa ends it", becomes(names, { "alpha", "beta" }), { "alpha", "beta" })
local crash = a.ask("return vim.uv.os_getpid()") --[[@as integer]]
vim.uv.kill(crash, "sigkill")
check("a crashed one is cleaned up", becomes(names, { "beta" }), { "beta" })

-- What the panel shows
local lines, _, items = live.render({
	sessions = {
		{
			name = "app",
			folder = "/p/app",
			current = true,
			status = { unsaved = 0, terminals = 0, uis = 1, active = 1 },
		},
		{ name = "api", folder = "/p/api", status = { unsaved = 2, terminals = 1, uis = 0, active = os.time() - 120 } },
		{ name = "web", folder = "/p/web", status = { unsaved = 0, terminals = 0, uis = 1, active = 1 } },
		{ name = "two", folder = "/p/two", status = { unsaved = 0, terminals = 0, uis = 3, active = 1 } },
		{ name = "me", folder = "/p/me", current = true, status = { unsaved = 0, terminals = 0, uis = 2, active = 1 } },
		{ name = "old", folder = "/p/old" },
	},
})
local text = table.concat(lines, "\n")
for _, want in ipairs({
	"● app",
	"used 2m ago, 2 unsaved files and 1 running terminal",
	"● app   here",
	"open in 1 window ",
	"open in 3 windows",
	"here, 2 windows connected",
	"not answering",
	"/p/api",
}) do
	check("shows " .. want, text:find(want, 1, true) ~= nil, true)
end
vim.env.NVIM = "/tmp/outer"
local shell_lines = live.shell_lines({
	sessions = {
		{ name = "in", folder = "/p/in", addr = "/s/in.sock", server = "/tmp/outer" },
		{ name = "old", folder = "/p/old", addr = "/s/old.sock", server = "/tmp/other" },
	},
})
check("nvl leaves out the one it runs inside", shell_lines, { "/s/old.sock\t! old\t  not answering\t  /p/old" })
check("each on a line to pick", vim.tbl_count(items), 6)
check("an empty list says how to start", live.render({ sessions = {} })[2]:find("No live sessions yet") ~= nil, true)

for _, nvim in ipairs({ a, b, c, d, e, f, g, again }) do
	nvim.ask("vim.schedule(function() vim.cmd('qall!') end)")
end
vim.fn.jobwait(jobs, 2000)
vim.fn.delete(tmp, "rf")
print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
