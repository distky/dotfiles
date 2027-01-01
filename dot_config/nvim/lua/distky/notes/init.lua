-- Notes: the vault, its daily notes and the pickers over it.
-- markdown-oxide (languages/notes.lua) owns the links, backlinks, completion and
-- rename; this module owns where the vault is and what a daily note is, so
-- keymaps never build a path themselves.
--
--   M.vault              absolute vault directory ($NOTES_DIR, default ~/notes)
--   M.in_vault(path)     true when a file lives in the vault
--   M.open_daily(offset) edit the daily note `offset` days from today (0, -1, 1)
--   M.task()             prompt for a task and add it as `- [ ]` under `## Tasks` in today's note
--   M.idea()             the same under `## Ideas`, timestamped and tagged #idea; M.ideas() lists them all
--   M.tags()             every tag with its count; picking one lists where it is used
--   M.journal()          edit Journal.md, the list of every daily note (kept up to date)
--   M.plan()             one line ("tomorrow 14:00 meeting") into that day's `## Schedule`, in time order
--   M.agenda()           Telescope list of everything scheduled from today on, and task deadlines
--   M.new()              prompt for a title and edit that note; a missing one is created,
--                        from one of the vault's templates/ if you pick one
--   M.find() / M.grep()  Telescope over the vault only
--   M.tasks()            every open `- [ ]` task in the vault, in Telescope
--   M.rename([path])     rename a note (default: current) and rewrite every link to it
--   M.smart_rename()     <leader>rn: LSP rename outside the vault; inside, see its comment
--   M.explore()          toggle the file tree between the vault and its previous root
--   M.fill(buf)          give an empty note its template (after/ftplugin/markdown.lua calls it)
--   M.on_rename(...)     markdown-oxide's rename handler (languages/notes.lua)
--   M.toggle_task()      cycle the current line: text -> `- [ ]` -> `- [x]` -> `- [ ]`
--   M.set_deadline()     prompt for the current task's deadline and repeat
--   M.clock()            start or stop the current task's clock; M.times() lists tracked time
--
-- Daily notes are <vault>/daily/<%Y-%m-%d>.md; the folder and format mirror
-- dot_config/moxide/settings.toml, which the server reads.
-- What a note contains when it is new is notes/format.lua's; how a task's
-- deadline, repeat and clock are written is notes/tasks.lua's.
local M = {}

local format = require("distky.notes.format")
local tasks = require("distky.notes.tasks")

local DAILY_DIR = "daily"
local DAILY_FORMAT = "%Y-%m-%d"
local TEMPLATES_DIR = "templates"

M.vault = vim.fs.normalize(vim.env.NOTES_DIR or "~/notes"):gsub("/$", "")

function M.in_vault(path)
	return path ~= nil and path ~= "" and vim.fs.relpath(M.vault, vim.fs.normalize(path)) ~= nil
end

-- Lines of a note: its loaded buffer if there is one, else the file.
local function read(path)
	local buf = vim.fn.bufnr(path)
	if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then
		return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	end
	return vim.uv.fs_stat(path) and vim.fn.readfile(path) or {}
end

-- Make a buffer's lines `lines`, touching only the ones that differ so folds and
-- the cursor stay put.
local function set_lines(buf, lines)
	local old = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local first, same = 1, 0
	while first <= #old and first <= #lines and old[first] == lines[first] do
		first = first + 1
	end
	while same < #old - first + 1 and same < #lines - first + 1 and old[#old - same] == lines[#lines - same] do
		same = same + 1
	end
	vim.api.nvim_buf_set_lines(buf, first - 1, #old - same, false, vim.list_slice(lines, first, #lines - same))
end

-- Replace a note's lines, through its buffer when loaded (saved unless it had unsaved edits).
local function store(path, lines)
	local buf = vim.fn.bufnr(path)
	if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then
		local clean = not vim.bo[buf].modified
		set_lines(buf, lines)
		if clean then
			vim.api.nvim_buf_call(buf, function()
				vim.cmd("silent write")
			end)
		end
	else
		vim.fn.mkdir(vim.fs.dirname(path), "p")
		vim.fn.writefile(lines, path)
	end
end

-- The journal: a note listing every daily note, newest first, by month. Text
-- above the marker is yours; everything below is rebuilt when a daily note is created.
local JOURNAL = "Journal"
local MARKER = "<!-- daily-notes: generated below -->"

local function journal_path()
	return string.format("%s/%s.md", M.vault, JOURNAL)
end

local function noon(y, m, d)
	return os.time({ year = y, month = m, day = d, hour = 12 })
end

-- What a new note at `path` contains: its place in the vault says which kind it is.
-- `body` fills a note of no special kind.
local function template(path, body)
	local stem = vim.fn.fnamemodify(path, ":t:r")
	if path == journal_path() then
		return format.journal(MARKER)
	end
	local y, m, d = stem:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
	if y and vim.fs.dirname(path) == M.vault .. "/" .. DAILY_DIR then
		y, m, d = tonumber(y), tonumber(m), tonumber(d)
		local before, after = os.date(DAILY_FORMAT, noon(y, m, d - 1)), os.date(DAILY_FORMAT, noon(y, m, d + 1))
		return format.daily(noon(y, m, d), string.format("[[%s]] · [[%s]] ← → [[%s]]", JOURNAL, before, after))
	end
	return format.note(stem, os.time(), body)
end

-- Create the note at `path` from its template if it is missing or empty: the
-- server creates empty files. Returns true when it did.
local function ensure(path, body)
	if format.is_blank(read(path)) then
		store(path, template(path, body))
		return true
	end
	return false
end

-- Give an empty note its template as it opens, unsaved so it can be undone.
function M.fill(buf)
	local path = vim.fs.normalize(vim.api.nvim_buf_get_name(buf))
	if vim.bo[buf].buftype ~= "" or not vim.bo[buf].modifiable or not path:match("%.md$") or not M.in_vault(path) then
		return
	end
	if format.is_blank(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) then
		vim.api.nvim_buf_set_lines(buf, 0, -1, false, template(path))
	end
end

local function reindex()
	local lines = read(journal_path())
	local keep = {}
	for _, line in ipairs(lines) do
		table.insert(keep, line)
		if line == MARKER then
			break
		end
	end
	if keep[#keep] ~= MARKER then
		keep = format.is_blank(lines) and format.journal(MARKER) or vim.list_extend(vim.deepcopy(lines), { "", MARKER })
	end

	local days = {}
	local today = os.date(DAILY_FORMAT)
	for name, kind in vim.fs.dir(M.vault .. "/" .. DAILY_DIR) do
		local y, m, d = name:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)%.md$")
		-- planned days ahead live in the agenda, not the journal
		if kind == "file" and y and name:sub(1, -4) <= today then
			table.insert(days, { stem = name:sub(1, -4), time = os.time({ year = y, month = m, day = d, hour = 12 }) })
		end
	end
	table.sort(days, function(a, b)
		return a.time > b.time
	end)

	local month
	for _, day in ipairs(days) do
		local label = os.date("%B %Y", day.time)
		if label ~= month then
			month = label
			vim.list_extend(keep, { "", "## " .. label, "" })
		end
		table.insert(keep, string.format("- [[%s]] %s", day.stem, os.date("%A", day.time)))
	end
	if table.concat(keep, "\n") ~= table.concat(lines, "\n") then
		store(journal_path(), keep)
	end
end

-- Path of the daily note `offset` days from today, created from the template
-- (and added to the journal) the first time.
local function daily(offset)
	local now = os.date("*t")
	-- noon sidesteps DST edges; os.time normalises day overflow
	local day = os.date(DAILY_FORMAT, noon(now.year, now.month, now.day + offset))
	local path = string.format("%s/%s/%s.md", M.vault, DAILY_DIR, day)
	if ensure(path) then
		reindex()
	end
	return path
end

function M.open_daily(offset)
	local path = daily(offset or 0)
	reindex()
	vim.cmd.edit(vim.fn.fnameescape(path))
end

function M.journal()
	reindex()
	vim.cmd.edit(vim.fn.fnameescape(journal_path()))
end

-- Line index after which a new entry goes in `heading`'s section (before its
-- trailing blanks), or nil when the note has no such section.
local function section_end(lines, heading)
	local from
	for i, line in ipairs(lines) do
		if line == heading then
			from = i
		elseif from and line:match("^#+%s") then
			local last = i - 1
			while last > from and lines[last] == "" do
				last = last - 1
			end
			return last
		end
	end
	if from then
		local last = #lines
		while last > from and lines[last] == "" do
			last = last - 1
		end
		return last
	end
end

-- Add a section with its first entry, before the sections that come after it in
-- format.sections, or at the end.
local function add_section(lines, heading, entry)
	local later = {}
	for i = #format.sections, 1, -1 do
		if format.sections[i] == heading then
			break
		end
		later[format.sections[i]] = true
	end
	local at = #lines + 1
	for i, line in ipairs(lines) do
		if later[line] then
			at = i
			break
		end
	end
	while at > 1 and lines[at - 1] == "" do
		table.remove(lines, at - 1)
		at = at - 1
	end
	local block = { "", heading, entry }
	if at <= #lines then
		table.insert(block, "")
	end
	for i, line in ipairs(block) do
		table.insert(lines, at + i - 1, line)
	end
	return lines
end

-- Put `entry` under `heading` in the note's lines, adding the section if it is
-- missing. With a `key`, bullets stay ordered by it
-- (an empty key, e.g. an all-day item, sorts first); without, it goes last.
local function insert_entry(lines, heading, entry, key)
	local last = section_end(lines, heading)
	if not last then
		return add_section(lines, heading, entry)
	end
	local at = last + 1
	if key then
		for j = last, 1, -1 do
			if lines[j] == heading then
				break
			end
			local existing = lines[j]:match("^%- (%d%d:%d%d)") or (lines[j]:match("^%- ") and "")
			if existing and existing > key then
				at = j
			end
		end
	end
	table.insert(lines, at, entry)
	return lines
end

-- Prompt for a line and add it to today's note under `heading`, as `bullet(text)`.
local function add_entry(heading, prompt, bullet)
	vim.ui.input({ prompt = prompt }, function(text)
		if not text or vim.trim(text) == "" then
			return
		end
		local path = daily(0)
		store(path, insert_entry(read(path), heading, bullet(vim.trim(text))))
		vim.notify("Added to " .. vim.fn.fnamemodify(path, ":t") .. " under " .. heading)
	end)
end

-- Ideas carry #idea so they can be found across days and promoted to notes later.
function M.idea()
	add_entry("## Ideas", "Idea: ", function(text)
		return string.format("- %s %s #idea", os.date("%H:%M"), text)
	end)
end

-- Path of every note in the vault, skipping hidden folders.
local function all_notes()
	local paths = {}
	local visible = function(dir)
		return not vim.fs.basename(dir):match("^%.")
	end
	for name, kind in vim.fs.dir(M.vault, { depth = 8, skip = visible }) do
		if kind == "file" and name:match("%.md$") then
			table.insert(paths, M.vault .. "/" .. name)
		end
	end
	table.sort(paths)
	return paths
end

-- Telescope over places in notes: { path, lnum, display }. With `choose`, over
-- anything with a `display`, and picking one calls choose(it) instead.
local function pick(title, found, choose)
	local conf = require("telescope.config").values
	require("telescope.pickers")
		.new({}, {
			prompt_title = title,
			finder = require("telescope.finders").new_table({
				results = found,
				entry_maker = function(e)
					return { value = e, display = e.display, ordinal = e.display, filename = e.path, lnum = e.lnum, col = 1 }
				end,
			}),
			sorter = conf.generic_sorter({}),
			previewer = not choose and conf.grep_previewer({}) or nil,
			attach_mappings = choose and function(buf)
				local actions = require("telescope.actions")
				actions.select_default:replace(function()
					local entry = require("telescope.actions.state").get_selected_entry()
					actions.close(buf)
					if entry then
						choose(entry.value)
					end
				end)
				return true
			end or nil,
		})
		:find()
end

-- Every use of a tag in the vault, as { name, path, lnum, display }: in
-- frontmatter, where it stands for the whole note, and as #tag in the text,
-- outside code.
local function tag_uses()
	local found = {}
	for _, path in ipairs(all_notes()) do
		local lines, stem = read(path), vim.fn.fnamemodify(path, ":t:r")
		for _, t in ipairs(format.tags(lines)) do
			table.insert(found, { name = t.name, path = path, lnum = t.lnum, display = stem })
		end
		local fenced = false
		for lnum, line in ipairs(lines) do
			if line:match("^%s*```") or line:match("^%s*~~~") then
				fenced = not fenced
			elseif not fenced and not format.in_frontmatter(lines, lnum) then
				for name in line:gsub("`[^`]*`", "`"):gmatch("%f[^%s%z(]#([%a_\128-\255][%w_/\128-\255-]*)") do
					name = name:gsub("/+$", "")
					table.insert(found, { name = name, path = path, lnum = lnum, display = stem .. "  " .. vim.trim(line) })
				end
			end
		end
	end
	return found
end

-- The uses of `tag` and of tags nested in it (tag/x).
local function tagged(tag, uses)
	return vim.tbl_filter(function(use)
		return use.name == tag or vim.startswith(use.name, tag .. "/")
	end, uses or tag_uses())
end

-- Every tag with how often it is used, most used first; picking one lists its uses.
function M.tags()
	local uses, tags, seen = tag_uses(), {}, {}
	for _, use in ipairs(uses) do
		if not seen[use.name] then
			seen[use.name] = true
			local count = #tagged(use.name, uses)
			table.insert(tags, { name = use.name, count = count, display = string.format("#%s  %d", use.name, count) })
		end
	end
	if #tags == 0 then
		return vim.notify("No tags yet")
	end
	table.sort(tags, function(a, b)
		return a.count == b.count and a.name < b.name or a.count > b.count
	end)
	pick("Tags", tags, function(tag)
		pick("#" .. tag.name, tagged(tag.name))
	end)
end

function M.ideas()
	local found = tagged("idea")
	if #found == 0 then
		return vim.notify("No ideas yet")
	end
	pick("Ideas", found)
end

-- Planning ahead -------------------------------------------------------------
-- One line: <when...> <what>. `when` is any of: a day (today, tomorrow, tmr,
-- +3, mon..sun or monday..sunday = the next one, 2026-12-24, 12-24) and a time
-- (14:00, 9:30, 2pm, 2:30pm), in any order. No day means today; no time means
-- all day, listed first. e.g. "tomorrow 14:00 sudden meeting", "fri Sam on leave #leave".
local WEEKDAYS = {}
for i, name in ipairs({ "sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday" }) do
	WEEKDAYS[name], WEEKDAYS[name:sub(1, 3)] = i, i
end

-- Days from today for a day word, or nil.
local function parse_day(word)
	word = word:lower()
	local now = os.date("*t")
	local today = noon(now.year, now.month, now.day)
	local days = function(t)
		return math.floor((t - today) / 86400 + 0.5)
	end
	if word == "today" then
		return 0
	elseif word == "tomorrow" or word == "tmr" then
		return 1
	elseif word:match("^%+%d+$") then
		return tonumber(word:sub(2))
	elseif WEEKDAYS[word] then
		return (WEEKDAYS[word] - now.wday) % 7 == 0 and 7 or (WEEKDAYS[word] - now.wday) % 7
	end
	local y, m, d = word:match("^(%d%d%d%d)%-(%d%d?)%-(%d%d?)$")
	if y then
		return days(noon(tonumber(y), tonumber(m), tonumber(d)))
	end
	m, d = word:match("^(%d%d?)%-(%d%d?)$")
	if m then
		local offset = days(noon(now.year, tonumber(m), tonumber(d)))
		return offset >= 0 and offset or days(noon(now.year + 1, tonumber(m), tonumber(d)))
	end
end

-- "fri+1w" -> the day as YYYY-MM-DD and its repeat; nil when it isn't a day.
local function parse_deadline(word)
	local every = word:match("%+[1-9]%d*[dwmy]$")
	local offset = parse_day(every and word:sub(1, -#every - 1) or word)
	if offset then
		local now = os.date("*t")
		return os.date("%Y-%m-%d", noon(now.year, now.month, now.day + offset)), every
	end
end

-- A task's deadline can be typed as any day a plan takes: "Pay rent @fri+1m".
function M.task()
	add_entry("## Tasks", "Task (@fri for a deadline, @fri+1w to repeat): ", function(text)
		return "- [ ] " .. text:gsub("%f[^%s%z]@(%S+)", function(word)
			local due, every = parse_deadline(word)
			return due and "@" .. due .. (every or "") or nil
		end)
	end)
end

-- "HH:MM" for a time word, or nil.
local function parse_time(word)
	word = word:lower()
	local h, min, ampm = word:match("^(%d%d?):(%d%d)(%a*)$")
	if not h then
		h, ampm = word:match("^(%d%d?)(am)$")
		if not h then
			h, ampm = word:match("^(%d%d?)(pm)$")
		end
		min = "00"
	end
	if not h or (ampm ~= "" and ampm ~= "am" and ampm ~= "pm") then
		return nil
	end
	h, min = tonumber(h), tonumber(min)
	if ampm == "pm" and h < 12 then
		h = h + 12
	elseif ampm == "am" and h == 12 then
		h = 0
	end
	if h > 23 or min > 59 then
		return nil
	end
	return string.format("%02d:%02d", h, min)
end

-- offset (days from today), time or nil, text
local function parse_plan(input)
	local words = vim.split(vim.trim(input), "%s+")
	local offset, time
	local i = 1
	while i <= #words do
		local day = offset == nil and parse_day(words[i]) or nil
		local at = time == nil and parse_time(words[i]) or nil
		if day then
			offset = day
		elseif at then
			time = at
		else
			break
		end
		i = i + 1
	end
	return offset or 0, time, table.concat(words, " ", i)
end

function M.plan()
	vim.ui.input({ prompt = "Plan (when + what): " }, function(input)
		if not input or vim.trim(input) == "" then
			return
		end
		local offset, time, text = parse_plan(input)
		if text == "" then
			return vim.notify("Plan what? e.g. tomorrow 14:00 meeting", vim.log.levels.WARN)
		end
		local path = daily(offset)
		local entry = time and string.format("- %s %s", time, text) or "- " .. text
		store(path, insert_entry(read(path), "## Schedule", entry, time or ""))
		vim.notify(string.format("%s: %s", vim.fn.fnamemodify(path, ":t:r"), entry:sub(3)))
	end)
end

-- What is coming up, by date: every `## Schedule` bullet from today on, in time
-- order, and every open task with a deadline, overdue ones included.
local function upcoming()
	local today, found = os.date(DAILY_FORMAT), {}
	local function add(day, path, lnum, text)
		local y, m, d = day:match("(%d+)%-(%d+)%-(%d+)")
		local label = os.date("%a", noon(tonumber(y), tonumber(m), tonumber(d)))
		table.insert(found, { day = day, path = path, lnum = lnum, display = string.format("%s %s  %s", day, label, text) })
	end
	for _, path in ipairs(all_notes()) do
		local day = vim.fs.dirname(path) == M.vault .. "/" .. DAILY_DIR and vim.fn.fnamemodify(path, ":t:r"):match("^%d%d%d%d%-%d%d%-%d%d$")
		local scheduled = false
		for lnum, line in ipairs(read(path)) do
			local task = tasks.parse(line)
			if line:match("^#+%s") then
				scheduled = line == "## Schedule"
			elseif task and task.due then
				if not task.done then
					add(task.due, path, lnum, (task.due < today and "OVERDUE  " or "due  ") .. task.text)
				end
			elseif scheduled and day and day >= today and line:match("^%- ") then
				add(day, path, lnum, line:sub(3))
			end
		end
	end
	table.sort(found, function(a, b)
		if a.day ~= b.day then
			return a.day < b.day
		end
		return a.path == b.path and a.lnum < b.lnum or a.path < b.path
	end)
	return found
end

function M.agenda()
	local found = upcoming()
	if #found == 0 then
		return vim.notify("Nothing scheduled")
	end
	pick("Upcoming", found)
end

-- Names of the user's own templates, <vault>/templates/<name>.md.
local function template_names()
	local names = {}
	for name, kind in vim.fs.dir(M.vault .. "/" .. TEMPLATES_DIR) do
		if kind == "file" and name:match("^[^.].*%.md$") then
			table.insert(names, name:sub(1, -4))
		end
	end
	table.sort(names)
	return names
end

function M.new()
	vim.ui.input({ prompt = "New note: " }, function(title)
		title = title and vim.trim(title) or ""
		if title == "" then
			return
		end
		local path = string.format("%s/%s.md", M.vault, title)
		local function open(body)
			ensure(path, body)
			vim.cmd.edit(vim.fn.fnameescape(path))
		end
		local choices = template_names()
		if #choices == 0 or not format.is_blank(read(path)) then
			return open()
		end
		table.insert(choices, 1, "Blank")
		vim.ui.select(choices, { prompt = "Template" }, function(name, index)
			if index == 1 then
				open()
			elseif name then
				open(format.body(read(string.format("%s/%s/%s.md", M.vault, TEMPLATES_DIR, name))))
			end
		end)
	end)
end

function M.find()
	vim.fn.mkdir(M.vault, "p")
	require("telescope.builtin").find_files({ cwd = M.vault, prompt_title = "Notes" })
end

function M.grep()
	vim.fn.mkdir(M.vault, "p")
	require("telescope.builtin").live_grep({ cwd = M.vault, prompt_title = "Search notes" })
end

function M.tasks()
	vim.fn.mkdir(M.vault, "p")
	require("telescope.builtin").grep_string({
		cwd = M.vault,
		search = "- [ ]", -- literal: grep_string escapes it unless use_regex is set
		prompt_title = "Open tasks",
	})
end

-- Rewrite links to note `old` as links to `new` ([[old]], [[old#h]], [[old|alias]],
-- ![[old]], [text](old), [text](old.md)). Returns notes changed, links changed.
local function relink(old, new)
	local o, n = vim.pesc(old), new:gsub("%%", "%%%%")
	local rules = {
		{ "%[%[" .. o .. "([%]#|^])", "[[" .. n .. "%1" },
		{ "%]%(" .. o .. "([#%)])", "](" .. n .. "%1" },
		{ "%]%(" .. o .. "%.md([#%)])", "](" .. n .. ".md%1" },
	}
	local files, links = 0, 0
	for name, kind in vim.fs.dir(M.vault, { depth = 8 }) do
		if kind == "file" and name:match("%.md$") then
			local path = M.vault .. "/" .. name
			local buf = vim.fn.bufnr(path)
			local loaded = buf ~= -1 and vim.api.nvim_buf_is_loaded(buf)
			local lines = loaded and vim.api.nvim_buf_get_lines(buf, 0, -1, false) or vim.fn.readfile(path)
			local changed = 0
			for i, line in ipairs(lines) do
				for _, rule in ipairs(rules) do
					local count
					line, count = line:gsub(rule[1], rule[2])
					changed = changed + count
				end
				lines[i] = line
			end
			if changed > 0 then
				files, links = files + 1, links + changed
				if loaded then
					local clean = not vim.bo[buf].modified
					vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
					if clean then
						vim.api.nvim_buf_call(buf, function()
							vim.cmd("silent write")
						end)
					end
				else
					vim.fn.writefile(lines, path)
				end
			end
		end
	end
	return files, links
end

-- Rename the note at `path` (default: the current buffer) and every link to it.
function M.rename(path)
	local old_path = path or vim.api.nvim_buf_get_name(0)
	if not M.in_vault(old_path) then
		return vim.notify("Not a note in the vault", vim.log.levels.WARN)
	end
	local dir, old = vim.fs.dirname(old_path), vim.fn.fnamemodify(old_path, ":t:r")
	vim.ui.input({ prompt = "Rename note: ", default = old }, function(new)
		new = new and vim.trim(new):gsub("%.md$", "") or ""
		if new == "" or new == old then
			return
		end
		local new_path = string.format("%s/%s.md", dir, new)
		if vim.uv.fs_stat(new_path) then
			return vim.notify(new .. ".md already exists", vim.log.levels.ERROR)
		end
		vim.cmd("silent update")
		local files, links = relink(old, new)
		local lines, retitled = format.retitle(read(old_path), old, new)
		if retitled then
			store(old_path, lines)
		end
		-- renames the file and its buffer, and tells the language servers
		vim.lsp.util.rename(old_path, new_path)
		vim.notify(string.format("%s -> %s (%d links in %d notes)", old, new, links, files))
	end)
end

-- The note named by the [[wikilink]] under the cursor, or nil.
local function linked_note()
	local line, col = vim.api.nvim_get_current_line(), vim.api.nvim_win_get_cursor(0)[2] + 1
	local from = 1
	while true do
		local s, e, inner = line:find("%[%[([^%]]+)%]%]", from)
		if not s then
			return nil
		end
		if col >= s and col <= e then
			local name = vim.trim(inner:match("^[^#|]*"))
			local found = vim.fs.find(name .. ".md", { path = M.vault, type = "file", limit = 1 })[1]
			if not found then
				vim.notify("No note named " .. name, vim.log.levels.WARN)
			end
			return found or false
		end
		from = e + 1
	end
end

-- <leader>rn. Outside the vault it is the plain LSP rename. Inside, where the
-- server's rename renames the current file whatever the cursor is on:
--   on a [[link]]        rename the linked note and its links
--   on a heading or tag  LSP rename (heading text, tag, and the links to them);
--                        a tag is #tag in the text or an entry of the frontmatter's tags
--   anywhere else        rename the current note
function M.smart_rename()
	if not M.in_vault(vim.api.nvim_buf_get_name(0)) then
		return vim.lsp.buf.rename()
	end
	local note = linked_note()
	if note then
		return M.rename(note)
	elseif note == false then
		return
	end
	local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
	local row, col = unpack(vim.api.nvim_win_get_cursor(0))
	if format.in_frontmatter(lines, row) then
		for _, t in ipairs(format.tags(lines)) do
			if t.lnum == row and col + 1 >= t.from and col + 1 <= t.to then
				return vim.lsp.buf.rename()
			end
		end
	elseif lines[row]:match("^#+%s") or vim.fn.expand("<cWORD>"):match("^#[%w_/-]+") then
		return vim.lsp.buf.rename()
	end
	M.rename()
end

-- The server renames a tag to `#new` everywhere, but in frontmatter that starts
-- a YAML comment and the tag is lost, so there the edit loses its `#`.
function M.on_rename(err, result, ctx, config)
	local function clean(uri, edits)
		local lines = read(vim.uri.to_fname(uri))
		for _, edit in ipairs(edits) do
			if edit.newText and format.in_frontmatter(lines, edit.range.start.line + 1) then
				edit.newText = edit.newText:gsub("^#+", "")
			end
		end
	end
	for _, change in ipairs(result and result.documentChanges or {}) do
		if change.edits then
			clean(change.textDocument.uri, change.edits)
		end
	end
	for uri, edits in pairs(result and result.changes or {}) do
		clean(uri, edits)
	end
	return vim.lsp.handlers["textDocument/rename"](err, result, ctx, config)
end

-- Toggle the file tree between the vault and the root it had before.
local tree_before
function M.explore()
	vim.fn.mkdir(M.vault, "p")
	local api = require("nvim-tree.api")
	local root = require("nvim-tree.core").get_cwd() or vim.fn.getcwd()
	local target
	if root == M.vault then
		target, tree_before = tree_before or vim.fn.getcwd(), nil
	else
		target, tree_before = M.vault, root
	end
	api.tree.open({ path = target })
	api.tree.change_root(target) -- open() keeps the root of a tree that is already loaded
	if target == M.vault then
		api.tree.find_file({ buf = vim.api.nvim_get_current_buf(), open = false, focus = false })
	end
end

-- The task keys act on the cursor's line.
local function cursor_line()
	return vim.api.nvim_get_current_buf(), vim.api.nvim_win_get_cursor(0)[1]
end

function M.toggle_task()
	local buf, row = cursor_line()
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	row = tasks.toggle(lines, row, os.time())
	set_lines(buf, lines)
	vim.api.nvim_win_set_cursor(0, { row, vim.api.nvim_win_get_cursor(0)[2] })
end

function M.set_deadline()
	local buf, row = cursor_line()
	local task = tasks.parse(vim.api.nvim_get_current_line())
	if not task then
		return vim.notify("Not on a task", vim.log.levels.WARN)
	end
	local default = task.due and task.due .. (task.every or "") or ""
	vim.ui.input({ prompt = "Deadline (fri, 12-30, +3; add +1w to repeat; empty for none): ", default = default }, function(input)
		if not input then
			return
		end
		local due, every
		if vim.trim(input) ~= "" then
			due, every = parse_deadline((input:gsub("%s+", "")))
			if not due then
				return vim.notify("No date in: " .. input, vim.log.levels.WARN)
			end
		end
		local line = vim.api.nvim_buf_get_lines(buf, row - 1, row, false)[1]
		vim.api.nvim_buf_set_lines(buf, row - 1, row, false, { tasks.set_due(line, due, every) })
	end)
end

local function duration(seconds)
	local minutes = math.floor(seconds / 60)
	return string.format("%d:%02d", math.floor(minutes / 60), minutes % 60)
end

-- Start the clock of the task at the cursor, or stop it. Only one runs at a
-- time, in the whole vault: starting another stops it, and so does the key
-- anywhere that isn't a task.
function M.clock()
	local now = os.time()
	local here = vim.fs.normalize(vim.api.nvim_buf_get_name(0))
	local _, row = cursor_line()
	local target = M.in_vault(here) and tasks.task_at(vim.api.nvim_buf_get_lines(0, 0, -1, false), row) or nil
	local messages = {}
	for _, path in ipairs(all_notes()) do
		local lines = read(path)
		local n = tasks.running(lines)
		while n do
			table.insert(messages, string.format("Stopped after %s: %s", duration(tasks.stop(lines, n, now)), tasks.parse(lines[n]).text))
			store(path, lines)
			if path == here and n == target then
				target = nil
			end
			n = tasks.running(lines)
		end
	end
	if target then
		local lines = read(here)
		table.insert(messages, "Started: " .. tasks.parse(lines[target]).text)
		tasks.start(lines, target, now)
		store(here, lines)
	end
	if #messages == 0 then
		return vim.notify("Not on a task, and no clock is running", vim.log.levels.WARN)
	end
	vim.notify(table.concat(messages, "\n"))
end

-- Tasks with tracked time: today, the last seven days and in all, the running
-- one first, then the most time this week.
function M.times()
	local now, found = os.time(), {}
	local today = os.date("%Y-%m-%d", now)
	local date = os.date("*t", now)
	local week_start = os.date("%Y-%m-%d", noon(date.year, date.month, date.day - 6))
	for _, path in ipairs(all_notes()) do
		for _, task in ipairs(tasks.tracked(read(path), now)) do
			local day, week, all = 0, 0, 0
			for _, s in ipairs(task.sessions) do
				local on = os.date("%Y-%m-%d", s.from)
				day = day + (on == today and s.seconds or 0)
				week = week + (on >= week_start and s.seconds or 0)
				all = all + s.seconds
			end
			table.insert(found, {
				path = path,
				lnum = task.n,
				running = task.running,
				week = week,
				display = string.format("%6s today %6s week %6s all  %s%s", duration(day), duration(week), duration(all), task.running and "[running] " or "", task.text),
			})
		end
	end
	if #found == 0 then
		return vim.notify("No tracked time yet")
	end
	table.sort(found, function(a, b)
		if a.running ~= b.running then
			return a.running
		elseif a.week ~= b.week then
			return a.week > b.week
		end
		return a.path == b.path and a.lnum < b.lnum or a.path < b.path
	end)
	pick("Tracked time", found)
end

return M
