-- A floating panel that refreshes itself while open. It owns the window, the
-- keys and the busy line; what it shows and what its keys do come from the caller
-- (container/panel.lua, live_sessions.lua).
local M = {}

local REFRESH_MS = 2000
local ns = vim.api.nvim_create_namespace("distky_panel")

function M.age(seconds)
	if seconds < 60 then
		return seconds .. "s"
	elseif seconds < 3600 then
		return math.floor(seconds / 60) .. "m"
	end
	return string.format("%dh %dm", math.floor(seconds / 3600), math.floor(seconds % 3600 / 60))
end

-- opts:
--   title, filetype
--   indent             where a wrapped line continues, in columns
--   snapshot(cb)       calls back with the info to show
--   render(info)       returns lines, highlights ({ row, start column, end column,
--                      group }, rows from 0) and, for a panel to pick from, its
--                      items: line number (from 1) -> { id = … }. info.busy is the
--                      text of the action in progress.
--   actions            key -> { run, busy }. run(done, close, item) calls done to
--                      refresh; busy is shown until it does. item is the picked one.
function M.open(opts)
	local buf = vim.api.nvim_create_buf(false, true)
	vim.bo[buf].bufhidden = "wipe"
	vim.bo[buf].filetype = opts.filetype
	local win = vim.api.nvim_open_win(buf, true, {
		relative = "editor",
		style = "minimal",
		border = "rounded",
		title = " " .. opts.title .. " ",
		title_pos = "center",
		width = 1,
		height = 1,
		row = 0,
		col = 0,
	})
	vim.wo[win].wrap = true
	vim.wo[win].breakindentopt = "shift:" .. (opts.indent or 0)

	local busy, last
	local items, picked = {}, nil -- the items by line, and the id of the picked one
	local function open()
		return vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_win_is_valid(win)
	end
	local function close()
		if vim.api.nvim_win_is_valid(win) then
			vim.api.nvim_win_close(win, true)
		end
	end

	-- Put the cursor on the line of the picked item or, if that is gone, on the
	-- nearest one.
	local function pick(row)
		local nearest
		for line, item in pairs(items) do
			if item.id == picked then
				nearest = line
				break
			elseif
				not nearest
				or math.abs(line - row) < math.abs(nearest - row)
				or (math.abs(line - row) == math.abs(nearest - row) and line < nearest)
			then
				nearest = line
			end
		end
		vim.wo[win].cursorline = nearest ~= nil
		if nearest then
			picked = items[nearest].id
			vim.api.nvim_win_set_cursor(win, { nearest, 0 })
		end
	end

	local function draw(info)
		last = info
		info.busy = busy
		local lines, marks, new_items = opts.render(info)
		local width = 0
		for _, line in ipairs(lines) do
			width = math.max(width, vim.api.nvim_strwidth(line) + 2)
		end
		width = math.min(width, vim.o.columns - 4)
		local row = vim.api.nvim_win_get_cursor(win)[1]
		vim.bo[buf].modifiable = true
		vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
		vim.bo[buf].modifiable = false
		vim.api.nvim_win_resize(win, width, -1)
		local rows = vim.api.nvim_win_text_height(win, {}).all -- counts wrapped lines
		local height = math.min(rows, vim.o.lines - 4)
		vim.api.nvim_win_set_config(win, {
			relative = "editor",
			width = width,
			height = height,
			row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1),
			col = math.floor((vim.o.columns - width) / 2),
		})
		vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
		for _, mark in ipairs(marks) do
			vim.api.nvim_buf_set_extmark(buf, ns, mark[1], mark[2], { end_col = mark[3], hl_group = mark[4] })
		end
		items = new_items or {}
		pick(row)
	end

	local function refresh(again)
		opts.snapshot(function(info)
			if not open() then
				return
			end
			draw(info)
			if again then
				vim.defer_fn(function()
					if open() then
						refresh(true)
					end
				end, REFRESH_MS)
			end
		end)
	end

	-- Moving the cursor picks the item it lands on, or the next one that way.
	vim.api.nvim_create_autocmd("CursorMoved", {
		buffer = buf,
		callback = function()
			if not next(items) then
				return
			end
			local row = vim.api.nvim_win_get_cursor(win)[1]
			picked = items[row] and items[row].id
			pick(row)
		end,
	})

	local function map(key, fn)
		vim.keymap.set("n", key, fn, { buffer = buf, nowait = true, silent = true })
	end
	map("q", close)
	map("<Esc>", close)
	for key, action in pairs(opts.actions) do
		map(key, function()
			if busy then
				return
			end
			busy = action.busy
			if busy and last then
				draw(last)
			end
			local item = items[vim.api.nvim_win_get_cursor(win)[1]]
			-- Deferred, so the line above is on screen before run blocks.
			vim.defer_fn(function()
				action.run(function()
					busy = nil
					if open() then
						refresh()
					end
				end, close, item)
			end, busy and 20 or 0)
		end)
	end
	refresh(true)
	return win
end

return M
