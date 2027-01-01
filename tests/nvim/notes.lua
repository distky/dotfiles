-- What new notes contain and how tags behave in frontmatter and text
-- (lua/distky/notes/init.lua, notes/format.lua, notes/tasks.lua), in a temporary vault. The rename
-- checks use the real markdown-oxide when Mason has installed it.
-- Run from the repo root:  nvim --headless -l tests/nvim/notes.lua
---@diagnostic disable: duplicate-set-field -- stand-ins replace real functions
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
-- The runtimepath loader runs before package.path, so put the source tree first
-- or require() finds the deployed ~/.config/nvim copy instead.
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. package.path
vim.o.swapfile = false
vim.o.hidden = true

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end

local vault = vim.uv.fs_realpath(vim.fn.tempname():match("^(.*)/")) .. "/vault"
vim.fn.mkdir(vault .. "/daily", "p")
vim.env.NOTES_DIR = vault
vim.notify = function() end
local answer
vim.ui.input = function(_, done)
	done(answer)
end

local notes = require("distky.notes")
local format = require("distky.notes.format")
local function file(name)
	return vim.fn.readfile(vault .. "/" .. name)
end
local function buffer()
	return vim.api.nvim_buf_get_lines(0, 0, -1, false)
end
local function write(name, lines)
	vim.fn.writefile(lines, vault .. "/" .. name)
end

-- New notes
local today = os.date("%Y-%m-%d")
notes.open_daily(0)
local daily = file("daily/" .. today .. ".md")
check("daily: frontmatter", vim.list_slice(daily, 1, 6), {
	"---",
	"title: " .. os.date("%A, %d %B %Y"),
	"date: " .. today,
	"tags: []",
	"---",
	"",
})
check("daily: links", daily[7]:match("^%[%[Journal%]%] · %[%[[%d-]+%]%] ← → %[%[[%d-]+%]%]$") ~= nil, true)
check("journal: frontmatter", file("Journal.md")[2], "title: Journal")
check("journal: lists the day", vim.tbl_contains(file("Journal.md"), "- [[" .. today .. "]] " .. os.date("%A")), true)

answer = "Plan: the #1 thing"
notes.new()
check("new: title is quoted when YAML needs it", file(answer .. ".md")[2], 'title: "Plan: the #1 thing"')
check("new: no tags yet", file(answer .. ".md")[4], "tags: []")

-- Your own templates
local offered, choose
vim.ui.select = function(items, _, done)
	offered = items
	done(choose and items[choose], choose)
end
vim.fn.mkdir(vault .. "/templates")
write("templates/Project.md", { "---", "title: Project", "---", "", "Goal: ", "", "## Notes", "" })
write("templates/Idea.md", { "Why: " })
answer, choose = "From template", 3
notes.new()
check("template: blank first, then yours", offered, { "Blank", "Idea", "Project" })
check("template: its text under the note's own frontmatter", { file("From template.md")[2], vim.list_slice(file("From template.md"), 5) }, {
	"title: From template",
	{ "---", "", "Goal: ", "", "## Notes" },
})
answer, choose = "From blank", 1
notes.new()
check("template: blank", vim.list_slice(file("From blank.md"), 5), { "---", "", "" })
answer, choose = "Cancelled", nil
notes.new()
check("template: cancelling creates nothing", vim.uv.fs_stat(vault .. "/Cancelled.md"), nil)
answer, offered = "From template", nil
notes.new()
check("template: not asked for a note that exists", { offered == nil, buffer()[7] }, { true, "Goal: " })

-- Empty notes, as the server creates them
write("daily/2026-12-31.md", {})
vim.cmd.edit(vault .. "/daily/2026-12-31.md")
notes.fill(0)
check("fill: an empty day gets its own date", { buffer()[2], buffer()[7] }, {
	"title: Thursday, 31 December 2026",
	"[[Journal]] · [[2026-12-30]] ← → [[2027-01-01]]",
})
check("fill: leaves saving to you", vim.bo.modified, true)
vim.cmd("silent write")
write("Old.md", { "# Old", "" })
vim.cmd.edit(vault .. "/Old.md")
notes.fill(0)
check("fill: a note with text is left alone", buffer(), { "# Old", "" })
vim.cmd.edit(vault .. "/../outside.md")
notes.fill(0)
check("fill: nothing outside the vault", buffer(), { "" })
local date = os.date("*t") --[[@as osdate]]
local tomorrow = os.date("%Y-%m-%d", os.time({ year = date.year, month = date.month, day = date.day + 1, hour = 12 })) --[[@as string]]
write("daily/" .. tomorrow .. ".md", {})
answer = "tomorrow 14:00 meeting"
notes.plan()
local planned = file("daily/" .. tomorrow .. ".md")
check("plan: an empty day is filled first", { planned[1], vim.tbl_contains(planned, "- 14:00 meeting") }, { "---", true })

-- Sections appear with their first entry, in a fixed order
check("daily: no sections to start with", #vim.tbl_filter(function(l)
	return l:match("^#") ~= nil
end, daily), 0)
local day = vault .. "/daily/" .. today .. ".md"
vim.fn.writefile(vim.list_extend(vim.list_slice(daily, 1, 8), { "free text", "" }), day)
vim.cmd("bwipeout! " .. vim.fn.fnameescape(day))
answer = "thought"
notes.idea()
answer = "today meeting"
notes.plan()
answer = "first"
notes.task()
answer = "second"
notes.task()
local body = vim.tbl_map(function(l)
	return (l:gsub("%d%d:%d%d", "TIME"))
end, vim.list_slice(file("daily/" .. today .. ".md"), 9))
check("sections: added in order, below your text", body, {
	"free text",
	"",
	"## Schedule",
	"- meeting",
	"",
	"## Tasks",
	"- [ ] first",
	"- [ ] second",
	"",
	"## Ideas",
	"- TIME thought #idea",
})

-- Reading tags
local function names(lines)
	return vim.tbl_map(function(t)
		return t.name
	end, format.tags(lines))
end
check("tags: list on one line", names({ "---", 'tags: [a, "b/c"] # note', "---", "#d" }), { "a", "b/c" })
check("tags: one per line", names({ "---", "tags:", "  - a", "  # gone", "- b-c", "date: x", "---" }), { "a", "b-c" })
check("tags: none without frontmatter", names({ "text", "tags: [a]" }), {})

-- Renaming a note
write("Alpha.md", format.note("Alpha", os.time()))
write("Links.md", { "[[Alpha]]" })
vim.cmd.edit(vault .. "/Alpha.md")
answer = "Beta"
notes.rename()
check("rename: title follows the file", file("Beta.md")[2], "title: Beta")
check("rename: links follow", file("Links.md"), { "[[Beta]]" })

-- Listing ideas
write("Big.md", { "---", "tags: [idea]", "---", "" })
write("Small.md", { "- 10:00 thing #idea", "- #ideas", "[[x#idea]]" })
local listed ---@type string[]
package.loaded["telescope.config"] = { values = { generic_sorter = function() end, grep_previewer = function() end } }
package.loaded["telescope.finders"] = { new_table = function(o) return o end }
local picked, attach
package.loaded["telescope.actions"] = {
	close = function() end,
	select_default = { replace = function(_, fn) picked = fn end },
}
package.loaded["telescope.pickers"] = {
	new = function(_, o)
		listed = vim.tbl_map(function(e)
			return e.display
		end, o.finder.results)
		attach = o.attach_mappings
		return { find = function() end }
	end,
}
notes.ideas()
check("ideas: frontmatter and text", vim.tbl_map(function(l)
	return (l:gsub("%d%d:%d%d", "TIME"))
end, listed), { "Big", "Small  - TIME thing #idea", today .. "  - TIME thought #idea" })

write("Code.md", { "`#no`", "```sh", "echo #no", "```", "see [[x#no]] (#idea/app) #1" })
notes.tags()
local function has(display)
	return vim.tbl_contains(listed, display)
end
local function lists(pattern)
	for _, line in ipairs(listed) do
		if line:match(pattern) then
			return true
		end
	end
	return false
end
check("tags: counted with nested ones, most used first", listed[1], "#idea  4")
check("tags: nested tag on its own", has("#idea/app  1"), true)
check("tags: code, links and numbers are not tags", lists("#no") or lists("#1"), false)
package.loaded["telescope.actions.state"] = {
	get_selected_entry = function()
		return { value = { name = "idea/app" } }
	end,
}
attach(0)
picked()
check("tags: picking one lists its uses", listed, { "Code  see [[x#no]] (#idea/app) #1" })

-- Tasks: deadlines, repeats and clocks
local tasks = require("distky.notes.tasks")
local function at(y, m, d, h, min)
	return os.time({ year = y, month = m, day = d, hour = h or 12, min = min or 0 })
end
local function ticked(line, now)
	local lines = { line }
	tasks.toggle(lines, 1, now)
	return lines
end
check("task: deadline and repeat", tasks.parse("- [ ] pay @2026-12-30+2w now"), { done = false, text = "pay now", due = "2026-12-30", every = "+2w" })
check("task: not a real date", tasks.parse("- [ ] pay @2026-13-40").due, nil)
check("task: not a date at all", tasks.parse("- [ ] ask@2026-12-30").due, nil)
check("toggle: text, open, done, open", { ticked("  buy"), ticked("* buy"), ticked("- [ ] buy", 0), ticked("- [x] buy") }, { { "  - [ ] buy" }, { "* [ ] buy" }, { "- [x] buy" }, { "- [ ] buy" } })
check("repeat: next one above", ticked("- [ ] a @2026-12-26+1w", at(2026, 12, 26)), { "- [ ] a @2027-01-02+1w", "- [x] a @2026-12-26" })
check("repeat: skips missed ones", ticked("- [ ] a @2026-12-01+1w", at(2026, 12, 26))[1], "- [ ] a @2026-12-29+1w")
check("repeat: done early", ticked("- [ ] a @2026-12-30+1d", at(2026, 12, 26))[1], "- [ ] a @2026-12-31+1d")
check("repeat: short month", ticked("- [ ] a @2027-01-31+1m", at(2027, 1, 31))[1], "- [ ] a @2027-02-28+1m")
check("repeat: leap day", ticked("- [ ] a @2028-02-29+1y", at(2028, 2, 29))[1], "- [ ] a @2029-02-28+1y")

local work = { "- [ ] work", "      details", "  - [ ] part", "- [ ] other" }
tasks.start(work, 1, at(2026, 12, 26, 23, 50))
check("clock: goes below the task's details", work[4], "  - clock: 2026-12-26 23:50 ->")
check("clock: running", { tasks.running(work), tasks.task_at(work, 4), tasks.task_at(work, 3) }, { 1, 1, 3 })
check("clock: past midnight", { tasks.stop(work, 1, at(2026, 12, 27, 0, 20)), work[4] }, { 1800, "  - clock: 2026-12-26 23:50 -> 2026-12-27 00:20" })
check("clock: stopped", tasks.running(work), nil)
check("clock: tracked", tasks.tracked(work, 0), { { n = 1, text = "work", running = false, sessions = { { from = at(2026, 12, 26, 23, 50), seconds = 1800 } } } })
local finished = { "- [ ] a", "  - clock: 2026-12-26 10:00 ->" }
tasks.toggle(finished, 1, at(2026, 12, 26, 11, 5))
check("clock: ticking the task stops it", finished, { "- [x] a", "  - clock: 2026-12-26 10:00 -> 11:05" })

answer = "rent @tomorrow+1m for @Sam"
notes.task()
check("task: typed deadline becomes a date", vim.tbl_contains(file("daily/" .. today .. ".md"), "- [ ] rent @" .. tomorrow .. "+1m for @Sam"), true)
write("Work.md", { "- [ ] late @2020-01-01", "- [x] past @2020-01-01", "- [ ] one", "- [ ] two" })
notes.agenda()
check("agenda: overdue first, done left out", listed[1], "2020-01-01 Wed  OVERDUE  late")
check("agenda: deadlines next to plans", {
	lists("^" .. vim.pesc(tomorrow) .. " %a+  due  rent for @Sam$"),
	lists("^" .. vim.pesc(tomorrow) .. " %a+  14:00 meeting$"),
	lists("past"),
}, { true, true, false })
vim.cmd.edit(vault .. "/Work.md")
vim.api.nvim_win_set_cursor(0, { 3, 0 })
notes.clock()
check("clock key: starts and saves", file("Work.md")[4]:match("^  %- clock: .+ %->$") ~= nil, true)
vim.api.nvim_win_set_cursor(0, { 5, 0 })
notes.clock()
check("clock key: another task stops the first", { file("Work.md")[4]:match("%-> %d%d:%d%d") ~= nil, tasks.running(file("Work.md")) }, { true, 5 })
notes.times()
check("times: running one first", { #listed, listed[1]:match("%[running%] two$") ~= nil }, { 2, true })
vim.cmd.edit(vault .. "/Links.md")
notes.clock()
check("clock key: stops from any note", tasks.running(file("Work.md")), nil)
vim.cmd.edit(vault .. "/Work.md")
vim.api.nvim_win_set_cursor(0, { 1, 0 })
answer = "2026-12-30 +1w"
notes.set_deadline()
check("deadline key: replaces it", buffer()[1], "- [ ] late @2026-12-30+1w")
answer = ""
notes.set_deadline()
check("deadline key: clears it", buffer()[1], "- [ ] late")
vim.cmd("silent write")

-- Renaming a tag through the server
local server = vim.fn.stdpath("data") .. "/mason/bin/markdown-oxide"
if vim.uv.fs_stat(server) then
	write("One.md", { "---", 'tags: [work, "work"]', "---", "", "text #work" })
	write("Two.md", { "---", "tags:", "  - work", "---", "" })
	vim.cmd.edit(vault .. "/One.md")
	local pack = require("distky.languages.notes").servers.markdown_oxide
	local id = vim.lsp.start({ name = "markdown_oxide", cmd = { server }, root_dir = vault, handlers = pack.handlers })
	vim.wait(10000, function()
		local client = vim.lsp.get_client_by_id(id)
		return client ~= nil and client.initialized == true
	end)
	vim.wait(1000)
	answer = "job"
	vim.api.nvim_win_set_cursor(0, { 2, 8 }) -- on the frontmatter's `work`
	notes.smart_rename()
	vim.wait(5000, function()
		return buffer()[5] == "text #job"
	end)
	check("tag rename: this note", { names(buffer()), buffer()[5] }, { { "job", "job" }, "text #job" })
	local two = vim.fn.bufnr(vault .. "/Two.md")
	check("tag rename: other notes", two ~= -1 and names(vim.api.nvim_buf_get_lines(two, 0, -1, false)), { "job" })
else
	print("skipped the tag rename: markdown-oxide is not installed")
end

print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
