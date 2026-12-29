-- Text with ANSI escape codes, as programs print it, in an ordinary buffer: colors
-- and styles become highlights, every other code is dropped.
local M = {}

local namespace = vim.api.nvim_create_namespace("distky_ansi")
local MAX_HELD = 4096 -- an unfinished code longer than this isn't one

---@class distky.AnsiState What carries over from one chunk of output to the next
---@field style table<string, any>
---@field held string the start of a code whose end hasn't arrived
---@return distky.AnsiState
function M.state()
	return { style = {}, held = "" }
end

-- --- highlight groups --------------------------------------------------------

local groups = {} -- group name -> style

-- The 16 basic colors are the colorscheme's, so they follow the appearance.
local function color(value)
	if type(value) == "number" then
		return vim.g["terminal_color_" .. value]
	end
	return value
end

local function define(name)
	local spec = vim.deepcopy(groups[name])
	spec.fg, spec.bg = color(spec.fg), color(spec.bg)
	vim.api.nvim_set_hl(0, name, spec)
end

vim.api.nvim_create_autocmd("ColorScheme", {
	group = vim.api.nvim_create_augroup("distky_ansi", { clear = true }),
	callback = function()
		for name in pairs(groups) do
			define(name)
		end
	end,
})

local function group(style)
	if next(style) == nil then
		return
	end
	local parts = {}
	for key, value in pairs(style) do
		table.insert(parts, key .. "_" .. tostring(value):gsub("#", ""))
	end
	table.sort(parts)
	local name = "Ansi_" .. table.concat(parts, "_")
	if not groups[name] then
		groups[name] = vim.deepcopy(style)
		define(name)
	end
	return name
end

-- --- parsing -----------------------------------------------------------------

local function rgb(r, g, b)
	if r and g and b and r < 256 and g < 256 and b < 256 then
		return ("#%02x%02x%02x"):format(r, g, b)
	end
end

local function indexed(i)
	if not i or i < 16 then
		return i
	elseif i < 232 then
		local function level(n)
			return n == 0 and 0 or 55 + 40 * n
		end
		i = i - 16
		return rgb(level(math.floor(i / 36)), level(math.floor(i / 6) % 6), level(i % 6))
	elseif i < 256 then
		local grey = 8 + 10 * (i - 232)
		return rgb(grey, grey, grey)
	end
end

local ON = { [1] = "bold", [2] = "dim", [3] = "italic", [4] = "underline", [7] = "reverse", [9] = "strikethrough" }
local OFF = {
	[22] = { "bold", "dim" },
	[23] = { "italic" },
	[24] = { "underline" },
	[27] = { "reverse" },
	[29] = { "strikethrough" },
	[39] = { "fg" },
	[49] = { "bg" },
}

local function restyle(style, params)
	local codes = vim.split(params, ";", { plain = true })
	local i = 1
	while i <= #codes do
		local parts = vim.tbl_map(tonumber, vim.split(codes[i], ":", { plain = true, trimempty = true }))
		local code = parts[1] or 0
		if code == 38 or code == 48 or code == 58 then
			local value
			if #parts > 1 then -- 38:5:n, 38:2:r:g:b or 38:2:<color space>:r:g:b
				value = parts[2] == 5 and indexed(parts[3]) or parts[2] == 2 and rgb(unpack(parts, #parts - 2))
			elseif codes[i + 1] == "5" then
				value = indexed(tonumber(codes[i + 2]))
				i = i + 2
			elseif codes[i + 1] == "2" then
				value = rgb(tonumber(codes[i + 2]), tonumber(codes[i + 3]), tonumber(codes[i + 4]))
				i = i + 4
			end
			if code ~= 58 then
				style[code == 38 and "fg" or "bg"] = value or nil
			end
		elseif code == 0 then
			for key in pairs(style) do
				style[key] = nil
			end
		elseif ON[code] then
			style[ON[code]] = parts[2] ~= 0 or nil -- 4:0 is no underline
		elseif OFF[code] then
			for _, key in ipairs(OFF[code]) do
				style[key] = nil
			end
		elseif code >= 30 and code <= 37 then
			style.fg = code - 30
		elseif code >= 40 and code <= 47 then
			style.bg = code - 40
		elseif code >= 90 and code <= 97 then
			style.fg = code - 90 + 8
		elseif code >= 100 and code <= 107 then
			style.bg = code - 100 + 8
		end
		i = i + 1
	end
end

-- The code at `at`, an ESC: where it ends, and its parameters if it sets a style.
-- Nothing when its end is still to come.
local function code_at(text, at)
	local rest = text:sub(at + 1, at + 1)
	if rest == "" then
		return
	elseif rest == "[" then
		local _, stop, params, final = text:find("^([\48-\63]*)[\32-\47]*([\64-\126])", at + 2)
		if stop then
			return stop, final == "m" and not params:find("[<-?]") and params or nil
		elseif text:find("^[\32-\63]*$", at + 2) then
			return
		end
		return at + 1
	elseif rest:find("[%]PX^_]") then -- a title, a link…: runs up to BEL or ESC \
		local bel = text:find("\7", at + 2, true)
		local _, st = text:find("\27\\", at + 2, true)
		if bel or st then
			return math.min(bel or math.huge, st or math.huge)
		end
		return #text - at > MAX_HELD and at + 1 or nil
	end
	local _, stop = text:find("^[\32-\47]*[\48-\126]", at + 1)
	if stop then
		return stop
	end
	return not text:find("^[\32-\47]*$", at + 1) and at or nil
end

-- `text` without its codes, and what to highlight in it: { from, to, group }, in
-- bytes from 0, `to` exclusive.
---@param state distky.AnsiState? pass the same one for each chunk of a program's output
function M.parse(text, state)
	state = state or M.state()
	text = (state.held .. text):gsub("\r\n", "\n")
	state.held = ""
	local out, length, spans = {}, 0, {}
	local at = 1
	while at <= #text do
		local esc = text:find("\27", at, true)
		local piece = text:sub(at, (esc or 0) - 1)
		if piece ~= "" then
			-- a \r\n with a code inside, which nvim-dap would still shorten
			if piece:sub(1, 1) == "\n" and length > 0 and out[#out]:sub(-1) == "\r" then
				out[#out] = out[#out]:sub(1, -2)
				length = length - 1
				local last = spans[#spans]
				if last and last[2] > length then
					last[2] = length
				end
			end
			local name = group(state.style)
			if name then
				table.insert(spans, { length, length + #piece, name })
			end
			table.insert(out, piece)
			length = length + #piece
		end
		if not esc then
			break
		end
		local stop, params = code_at(text, esc)
		if not stop then
			state.held = text:sub(esc)
			break
		end
		if params then
			restyle(state.style, params)
		end
		at = stop + 1
	end
	return table.concat(out), spans
end

-- --- buffers -----------------------------------------------------------------

---@class distky.AnsiMark A highlight at a place in a buffer, counted from 0
---@field [1] integer row
---@field [2] integer column
---@field [3] integer end row
---@field [4] integer end column
---@field [5] string group

-- Where the spans of `plain` are once it is in a buffer at (row, col).
---@return distky.AnsiMark[]
function M.marks(plain, spans, row, col)
	local marks = {}
	local start = -col -- the byte, counted in `plain`, at which `row` begins
	local newline = plain:find("\n", 1, true)
	local function locate(byte)
		while newline and newline <= byte do
			row, start = row + 1, newline
			newline = plain:find("\n", newline + 1, true)
		end
		return row, byte - start
	end
	for _, span in ipairs(spans) do
		local from_row, from_col = locate(span[1])
		local to_row, to_col = locate(span[2])
		table.insert(marks, { from_row, from_col, to_row, to_col, span[3] })
	end
	return marks
end

function M.place(buf, marks)
	for _, mark in ipairs(marks) do
		vim.api.nvim_buf_set_extmark(buf, namespace, mark[1], mark[2], {
			end_row = mark[3],
			end_col = mark[4],
			hl_group = mark[5],
		})
	end
end

-- The highlights of a buffer, for place() to put back.
---@return distky.AnsiMark[]
function M.read(buf)
	return vim.tbl_map(function(mark)
		return { mark[2], mark[3], mark[4].end_row, mark[4].end_col, mark[4].hl_group }
	end, vim.api.nvim_buf_get_extmarks(buf, namespace, 0, -1, { details = true }))
end

function M.clear(buf)
	vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
end

-- Fill a buffer with `text`.
function M.fill(buf, text)
	local plain, spans = M.parse(text)
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(plain, "\n"))
	M.clear(buf)
	M.place(buf, M.marks(plain, spans, 0, 0))
end

return M
