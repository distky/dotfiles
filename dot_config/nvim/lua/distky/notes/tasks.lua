-- Tasks in a note: checkboxes with a deadline, a repeat and tracked time, all
-- kept as text in the note. Works on lists of lines only; notes/init.lua saves them.
--
--   - [ ] Withdraw cash @2026-12-30        deadline
--   - [ ] Pay rent @2027-01-01+1m          repeats: +N and d, w, m or y
--     - clock: 2026-12-26 14:00 -> 15:10   tracked time; no end while it runs
--
-- `now` is an os.time() value; `n` a line number from 1.
--
--   M.parse(line)              { done, text, due, every } or nil when it isn't a task
--   M.set_due(line, due, every) the line with that deadline, or none when due is nil
--   M.toggle(lines, n, now)    text -> [ ] -> [x] -> [ ]; ticking stops the task's clock
--                              and, if it repeats, adds the next one above it. Returns n's new number
--   M.task_at(lines, n)        line number of the task that line n belongs to, or nil
--   M.running(lines)           line number of the task whose clock is running, or nil
--   M.start(lines, n, now)     start task n's clock
--   M.stop(lines, n, now)      stop task n's clock; returns the seconds it ran, or nil
--   M.tracked(lines, now)      { { n, text, running, sessions = { { from, seconds } } } }
local M = {}

local DAY = "%d%d%d%d%-%d%d%-%d%d"
local CLOCK = "^%s*%- clock: (" .. DAY .. ") (%d%d:%d%d) %->%s*(.-)%s*$"

---@return integer year, integer month, integer day
local function date_parts(day)
	local y, m, d = day:match("^(%d+)%-(%d+)%-(%d+)$")
	return tonumber(y) --[[@as integer]], tonumber(m) --[[@as integer]], tonumber(d) --[[@as integer]]
end

local function noon(day)
	local y, m, d = date_parts(day)
	return os.time({ year = y, month = m, day = d, hour = 12 })
end

-- Start, end (inclusive), day and repeat of a line's deadline.
local function deadline(line)
	local s, e, day = line:find("%s@(" .. DAY .. ")")
	if not s or os.date("%Y-%m-%d", noon(day)) ~= day then
		return nil
	end
	local every = line:match("^%+[1-9]%d*[dwmy]", e + 1)
	e = e + #(every or "")
	if line:sub(e + 1, e + 1):match("[%w+-]") then
		return nil
	end
	return s, e, day, every
end

function M.parse(line)
	local box, text = line:match("^%s*[-*+]%s+%[([ xX])%]%s?(.*)$")
	if not box then
		return nil
	end
	local s, e, due, every = deadline(" " .. text)
	if s then
		text = vim.trim((" " .. text):sub(1, s - 1) .. (" " .. text):sub(e + 1))
	end
	return { done = box ~= " ", text = text, due = due, every = every }
end

function M.set_due(line, due, every)
	local s, e = deadline(line)
	if s then
		line = line:sub(1, s - 1) .. line:sub(e + 1)
	end
	return due and string.format("%s @%s%s", line:gsub("%s+$", ""), due, every or "") or line
end

-- The first repeat of `day` that is after `today`. A month without that day
-- gives its last one (01-31 +1m is 02-28).
local function next_due(day, every, today)
	local count, unit = every:match("^%+(%d+)(%a)$")
	local y, m, d = date_parts(day)
	local step, times = tonumber(count), 0
	while true do
		times = times + 1
		local n, date = step * times, nil
		if unit == "d" or unit == "w" then
			date = { year = y, month = m, day = d + n * (unit == "w" and 7 or 1), hour = 12 }
		else
			local month = m + (unit == "m" and n or n * 12)
			local last = os.date("*t", os.time({ year = y, month = month + 1, day = 0, hour = 12 })).day
			date = { year = y, month = month, day = math.min(d, last), hour = 12 }
		end
		local found = os.date("%Y-%m-%d", os.time(date))
		if found > today then
			return found
		end
	end
end

local function indent(line)
	return #line:match("^%s*")
end

-- Last line of the task at n: everything below it that is indented deeper.
local function last_line(lines, n)
	local last = n
	while lines[last + 1] and lines[last + 1]:match("%S") and indent(lines[last + 1]) > indent(lines[n]) do
		last = last + 1
	end
	return last
end

function M.task_at(lines, n)
	local depth = math.huge
	for i = n, 1, -1 do
		if not lines[i]:match("%S") then
			return nil
		end
		if indent(lines[i]) < depth then
			if M.parse(lines[i]) then
				return i
			end
			depth = indent(lines[i])
			if depth == 0 then
				return nil
			end
		end
	end
end

-- A clock line's start and end times (no end while it runs), or nil.
local function session(line)
	local day, from, rest = line:match(CLOCK)
	if not day then
		return nil
	end
	local function at(on, clock)
		local h, min = clock:match("(%d+):(%d+)")
		return noon(on) + (tonumber(h) - 12) * 3600 + tonumber(min) * 60
	end
	if rest == "" then
		return at(day, from)
	end
	local to_day, to = rest:match("^(" .. DAY .. ") (%d%d:%d%d)$")
	to = to or rest:match("^%d%d:%d%d$")
	if to then
		return at(day, from), at(to_day or day, to)
	end
end

function M.running(lines)
	for i, line in ipairs(lines) do
		local from, to = session(line)
		local n = from and not to and M.task_at(lines, i)
		if n then
			return n
		end
	end
end

function M.start(lines, n, now)
	local entry = lines[n]:match("^%s*") .. os.date("  - clock: %Y-%m-%d %H:%M ->", now)
	table.insert(lines, last_line(lines, n) + 1, entry)
end

function M.stop(lines, n, now)
	for i = n + 1, last_line(lines, n) do
		local from, to = session(lines[i])
		if from and not to and M.task_at(lines, i) == n then
			local same_day = os.date("%Y-%m-%d", from) == os.date("%Y-%m-%d", now)
			lines[i] = lines[i]:gsub("%s*$", "") .. os.date(same_day and " %H:%M" or " %Y-%m-%d %H:%M", now)
			return math.max(0, now - from)
		end
	end
end

function M.tracked(lines, now)
	local found, by_line = {}, {}
	for i, line in ipairs(lines) do
		local from, to = session(line)
		local n = from and M.task_at(lines, i)
		if n then
			local task = by_line[n]
			if not task then
				task = { n = n, text = M.parse(lines[n]).text, running = false, sessions = {} }
				by_line[n] = task
				table.insert(found, task)
			end
			task.running = task.running or not to
			table.insert(task.sessions, { from = from, seconds = math.max(0, (to or now) - from) })
		end
	end
	return found
end

function M.toggle(lines, n, now)
	local line = lines[n]
	local task = M.parse(line)
	if not task then
		local lead, bullet, rest = line:match("^(%s*)([-*+])%s+(.*)$")
		if not bullet then
			lead, rest = line:match("^(%s*)(.*)$")
			bullet = "-"
		end
		lines[n] = string.format("%s%s [ ] %s", lead, bullet, rest)
		return n
	end
	if task.done then
		lines[n] = line:gsub("%[[xX]%]", "[ ]", 1)
		return n
	end
	M.stop(lines, n, now)
	-- the ticked one stops repeating, so ticking it again adds nothing
	lines[n] = M.set_due(line, task.due):gsub("%[ %]", "[x]", 1)
	if task.every then
		table.insert(lines, n, M.set_due(line, next_due(task.due, task.every, os.date("%Y-%m-%d", now)), task.every))
		return n + 1
	end
	return n
end

return M
