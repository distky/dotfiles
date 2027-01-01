-- Which program the debug keys act on (lua/distky/debug/sessions.lua), with a fake nvim-dap.
-- Run from the repo root:  nvim --headless -l tests/nvim/debug_sessions.lua
---@diagnostic disable: duplicate-set-field -- stand-ins replace real functions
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

local roots, current, calls = {}, nil, {}
---@type table<string, any>
local dap = {
	listeners = { before = { event_stopped = {} }, after = { initialize = {} }, on_session = {} },
	defaults = { fallback = {} },
}
function dap.sessions()
	return roots
end
function dap.session()
	return current
end
function dap.set_session(session)
	current = session
end
for _, name in ipairs({ "continue", "step_over", "terminate", "focus_frame" }) do
	dap[name] = function()
		table.insert(calls, name)
	end
end
package.loaded.dap = dap
-- The REPL as nvim-dap has it: one buffer for all programs, a prompt on its last line.
local repl_buf = vim.api.nvim_create_buf(false, true)
vim.bo[repl_buf].filetype = "dap-repl"
local repl = { commands = { clear = { ".clear" }, custom_commands = {} } }
function repl.clear()
	vim.api.nvim_buf_set_lines(repl_buf, 0, -1, false, { "" })
end
function repl.append(text, _, opts)
	local at = vim.api.nvim_buf_line_count(repl_buf) - 1
	if at == 0 or opts and opts.newline then
		vim.api.nvim_buf_set_lines(repl_buf, at, at, false, vim.split(text, "\n"))
	else
		local last = #vim.api.nvim_buf_get_lines(repl_buf, at - 1, at, false)[1]
		vim.api.nvim_buf_set_text(repl_buf, at - 1, last, at - 1, last, vim.split(text, "\n"))
	end
	return at
end
package.loaded["dap.repl"] = repl
package.loaded["dap-view.options.winbar"] = { set_winbar_opt = function() end }
local refreshed = 0
package.loaded["dap-view.refresher"] = {
	refresh_all_expressions = function()
		refreshed = refreshed + 1
	end,
}
local sessions = require("distky.debug.sessions")
sessions.setup()
local notes = {}
vim.notify = function(message)
	table.insert(notes, message)
end

local function session(id, name, parent)
	local s = { id = id, config = { name = name }, children = {}, parent = parent }
	if parent then
		parent.children[id] = s
	else
		roots[id] = s
	end
	return s
end
local function pause(s, file, line)
	s.stopped_thread_id, s.current_frame = 1, { line = line, source = { path = file } }
end
local function did()
	local done = calls
	calls = {}
	return done
end

check("nothing running", sessions.status(), "")
check("no panel title before anything ran", sessions.panel_title(), "")
sessions.continue()
check("continue starts when nothing runs", did(), { "continue" })

-- js-debug: a parent with a child
local web = session(1, "web")
local web_child = session(2, "web [1]", web)
local api = session(3, "api")
current = web
check("one entry per program", #sessions.programs(), 2)
check("keys reach the child, not the parent", sessions.focused().session, web_child)
check("status: running", sessions.status(), "▶ web +1")
check("panel title: running", sessions.panel_title(), "%<%#DiagnosticOk#▶ web +1%*")

sessions.on_paused("step_over")()
check("no step while running", did(), {})
pause(api, "/x/api.js", 7)
sessions.on_paused("step_over")()
check("moves to the paused one without stepping it", { did(), current }, { { "focus_frame" }, api })
sessions.on_paused("step_over")()
check("then steps it", did(), { "step_over" })
check("status: paused", sessions.status(), "⏸ api +1")

-- another program pauses meanwhile
local stopped = dap.listeners.before.event_stopped.distky_sessions
local body = {}
stopped(web_child, body)
check("a second pause leaves the cursor alone", body.preserveFocusHint, true)
body = {}
stopped(api, body)
check("the focused program's own pause moves it", body.preserveFocusHint, nil)
api.stopped_thread_id = nil
stopped(web_child, body)
check("so does a pause while the focused one runs", body.preserveFocusHint, nil)

-- choosing
local shown
local function choose(text)
	vim.ui.select = function(items, opts, cb)
		shown = vim.tbl_map(opts.format_item, items)
		for _, item in ipairs(items) do
			if opts.format_item(item):find(text, 1, true) then
				return cb(item)
			end
		end
	end
end
pause(web_child, "/x/web.js", 3)
choose("web")
sessions.pick()
check(
	"picker, current one first",
	shown,
	{ "api  (current, running)", "web  (paused at web.js:3)", "Start another…" }
)
check("picking focuses the child", current, web_child)
did()
choose("api")
sessions.quit()
check("quit asks which", { did(), current }, { { "terminate" }, api })
check("quit offers only single programs", #shown, 2)
sessions.quit_all()
check("quit all", did(), { "terminate", "terminate" })

api.config.request = "attach"
function api:disconnect(args)
	table.insert(calls, { "detach", args.terminateDebuggee })
end
choose("api")
sessions.quit()
check("quit leaves an attached program running", did(), { { "detach", false } })

sessions.enders.test = function(root)
	table.insert(calls, "ended " .. root.config.name)
	return true
end
sessions.quit()
check("a program with its own way to end isn't detached", did(), { "ended api" })
sessions.enders.test = nil

roots[3], current = nil, nil
dap.set_session(nil)
check("when one ends, focus moves to the other's child", current, web_child)
choose("web")
shown = nil
sessions.quit()
check("quit asks even when one is left", shown, { "web  (current, paused at web.js:3)" })
did()

-- telling what ended
web.on_close, api.on_close = {}, {}
dap.listeners.after.initialize.distky_sessions(web)
dap.listeners.after.initialize.distky_sessions(api)
notes = {}
api.on_close.distky_sessions(api)
vim.wait(100, function()
	return #notes > 0
end)
check("says what still runs", notes, { "api was quit. Still running: web" })
notes = {}
api.on_close.distky_sessions(api)
vim.wait(100, function()
	return #notes > 0
end)
check("says when one ended by itself", notes, { "api ended by itself. Still running: web" })
roots[3] = api

session(4, "api")
local page = session(5, "Browser: a running dev server")
page.config.type = "pwa-chrome"
page.config.url = "http://localhost:5173"
check(
	"names",
	vim.tbl_map(function(p)
		return p.name
	end, sessions.programs()),
	{ "web", "api", "api #2", "Browser: localhost:5173" }
)

-- each program has its own REPL text
local function shows()
	return vim.trim(table.concat(vim.api.nvim_buf_get_lines(repl_buf, 0, -1, false), "\n"))
end
local function says(from, text, category)
	dap.defaults.fallback.on_output(from, { output = text, category = category })
end
local function switch(to)
	dap.listeners.on_session.distky_output(current, to)
	current = to
end
local one = session(10, "one")
local one_child = session(11, "one [1]", one)
local two = session(12, "two")
switch(one)
says(one_child, "one a\n")
says(two, "two a\n")
says(one, "secret\n", "telemetry")
check("only the focused program's output", shows(), "one a")
repl.clear()
switch(one_child)
check("a js-debug child starting keeps the output", shows(), "one a")
switch(two)
says(one_child, "one b\n")
check("switching shows what the other printed meanwhile", shows(), "two a")
switch(one_child)
check("switching back keeps both parts", shows(), "one a\none b")

refreshed = 0
two.initialized = true
switch(two)
check("watches refresh for a running program", refreshed, 1)

one.on_close = {}
dap.listeners.after.initialize.distky_sessions(one)
says(one, "no newline")
one.on_close.distky_sessions(one)
roots[10] = nil
notes = {}
vim.wait(100, function()
	return #notes > 0
end)
choose("one  (ended")
sessions.pick()
check(
	"an ended program's output can be read, and says it ended",
	(shows():gsub("%d%d:%d%d:%d%d", "TIME")),
	"one a\none b\nno newline\n── one ended by itself at TIME ──"
)
choose("two")
sessions.pick()
check("picking the focused program brings its output back", shows(), "two a")
switch(session(13, "one"))
check("a new run starts empty", shows(), "")
check("and replaces the ended one", #require("distky.debug.output").ended(), 1) -- "api" ended above
repl.commands.custom_commands[".clear"]()
switch(two)
repl.commands.custom_commands[".clear"]()
check(".clear still clears", shows(), "")

-- colors: the highlighted texts in the REPL, with their group
local function colored()
	local found = {}
	for _, mark in ipairs(require("distky.debug.ansi").read(repl_buf)) do
		local text = vim.api.nvim_buf_get_text(repl_buf, mark[1], mark[2], mark[3], mark[4], {})
		table.insert(found, table.concat(text, "|") .. "=" .. mark[5])
	end
	return found
end
local red, blue = session(20, "red"), session(21, "blue")
switch(red)
says(red, "plain \27[31mred\nstill")
says(red, " red\27[0m plain\n")
check("codes are gone from the text", shows(), "plain red\nstill red plain")
local reds = { "red|still=Ansi_fg_1", " red=Ansi_fg_1" }
check("a color goes on in the next output", colored(), reds)
says(blue, "one\n\27[3")
says(blue, "4mblue\27[0m\n")
switch(blue)
check("output printed while hidden is colored", { shows(), colored() }, { "one\nblue", { "blue=Ansi_fg_4" } })
says(blue, "x \27[1mbold\27[0m\n")
check("and what comes after it", colored(), { "blue=Ansi_fg_4", "bold=Ansi_bold_true" })
switch(red)
check("switching back keeps the colors", { shows(), colored() }, { "plain red\nstill red plain", reds })
repl.append("\27[32mresult\27[0m", nil, { newline = true })
check("the result of an expression is colored", colored()[3], "result=Ansi_fg_2")
says(red, "\27[31mdied")
require("distky.debug.output").note(red, "── ended ──")
check("our own note isn't", { shows():match("[^\n]*$"), #colored() }, { "── ended ──", 4 })
repl.commands.custom_commands[".clear"]()
check(".clear clears the colors", colored(), {})

for id in pairs(roots) do
	roots[id] = nil
end
current = nil
check("panel title: how the last one ended", sessions.panel_title(), "%<%#DiagnosticError#■ one ended by itself%*")

print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
