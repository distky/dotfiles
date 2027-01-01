-- What a note looks like: YAML frontmatter (title, date, tags), then its body.
-- Works on lists of lines only; where notes live and how they are saved is notes/init.lua's.
--
--   M.daily(time, links)       a new daily note; `links` is its line of links to other notes.
--                              No sections: each is added with its first entry
--   M.sections                 those sections' headings, in the order they appear
--   M.note(title, time, body)  any other new note; `body` is its lines, empty by default
--   M.body(lines)              a note without its frontmatter and the blank lines around it
--   M.journal(marker)          a new Journal, ending in the marker its list goes under
--   M.is_blank(lines)          true when there is nothing in the note yet
--   M.in_frontmatter(lines, n) true when line n (from 1) is inside the frontmatter
--   M.tags(lines)              frontmatter tags: { { name, lnum, from, to } }, from 1, inclusive
--   M.retitle(lines, old, new) change the title when it is `old`; returns lines, changed
local M = {}

M.sections = { "## Schedule", "## Tasks", "## Ideas" }

-- A YAML value: quoted unless it is plainly text.
local function scalar(text)
	local reserved = { ["true"] = true, ["false"] = true, yes = true, no = true, on = true, off = true, null = true }
	if text:match("^%a[%w ,._()-]*$") and not reserved[text:lower()] then
		return text
	end
	return '"' .. text:gsub("\\", "\\\\"):gsub('"', '\\"') .. '"'
end

-- `tags` starts empty: a note's folder or name already says that it is a daily note.
local function build(title, time, body)
	return vim.list_extend({
		"---",
		"title: " .. scalar(title),
		"date: " .. os.date("%Y-%m-%d", time),
		"tags: []",
		"---",
		"",
	}, body)
end

function M.daily(time, links)
	return build(os.date("%A, %d %B %Y", time), time, {
		links,
		"",
		"",
	})
end

function M.note(title, time, body)
	return build(title, time, body or { "" })
end

function M.journal(marker)
	return build("Journal", os.time(), {
		"Every daily note, newest first. Write above the marker; the list below is generated.",
		"",
		marker,
	})
end

function M.is_blank(lines)
	return not table.concat(lines, "\n"):find("%S")
end

-- Line number of the closing `---`, or 0 without frontmatter.
local function closing(lines)
	if lines[1] and lines[1]:match("^%-%-%-%s*$") then
		for i = 2, #lines do
			if lines[i]:match("^%-%-%-%s*$") then
				return i
			end
		end
	end
	return 0
end

function M.body(lines)
	local first, last = closing(lines) + 1, #lines
	while first <= last and not lines[first]:find("%S") do
		first = first + 1
	end
	while last >= first and not lines[last]:find("%S") do
		last = last - 1
	end
	return vim.list_slice(lines, first, last)
end

function M.in_frontmatter(lines, n)
	return n >= 1 and n <= closing(lines)
end

-- Reads `tags: a`, `tags: [a, b]` and one `- a` per line, quoted or not.
function M.tags(lines)
	local found, inside = {}, false
	for lnum = 2, closing(lines) - 1 do
		local line = lines[lnum]
		local from = 1
		local key_end = select(2, line:find("^[%w_-]+:"))
		if key_end then
			inside = line:match("^tags?:") ~= nil
			from = key_end + 1
		end
		if inside then
			local comment = line:find("%f[^%s]#", from) or line:match("^()#")
			local text = line:sub(1, comment and comment - 1 or -1)
			while true do
				local s, e = text:find("[^%s,%[%]\"']+", from)
				if not s then
					break
				end
				local name = text:sub(s, e)
				if name ~= "-" then
					table.insert(found, { name = name, lnum = lnum, from = s, to = e })
				end
				from = e + 1
			end
		end
	end
	return found
end

function M.retitle(lines, old, new)
	for i = 2, closing(lines) - 1 do
		local value = lines[i]:match("^title:%s*(.-)%s*$")
		if value and (value == old or value == scalar(old) or value == '"' .. old .. '"' or value == "'" .. old .. "'") then
			lines[i] = "title: " .. scalar(new)
			return lines, true
		end
	end
	return lines, false
end

return M
