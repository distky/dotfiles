-- set leader key to space
vim.g.mapleader = " "

local keymap = vim.keymap -- for conciseness

---------------------
-- General Keymaps -------------------

-- use jk to exit insert mode
keymap.set("i", "jk", "<ESC>", { desc = "Exit insert mode with jk" })

-- move by screen line on wrapped text; with a count (5j) move by file line, matching relativenumber
keymap.set({ "n", "x" }, "j", "v:count == 0 ? 'gj' : 'j'", { expr = true, desc = "Down (screen line)" })
keymap.set({ "n", "x" }, "k", "v:count == 0 ? 'gk' : 'k'", { expr = true, desc = "Up (screen line)" })

-- clear search highlights
keymap.set("n", "<leader>nh", ":nohl<CR>", { desc = "Clear search highlights" })

-- clear multicursors (default <C-l> is taken by vim-tmux-navigator)
keymap.set("n", "<leader>mc", function()
	vim.api.nvim_buf_clear_namespace(0, vim.api.nvim_create_namespace("nvim.multicursor"), 0, -1)
end, { desc = "Clear multicursors" })

-- multicursor on every match of the current search
keymap.set("n", "<leader>mn", "zqgn", { remap = true, desc = "Multicursor on search matches" })
-- multicursor on every occurrence of the word under the cursor
keymap.set("n", "<leader>mw", "zq*gv", { remap = true, desc = "Multicursor on word" })


-- increment/decrement numbers
keymap.set("n", "<leader>+", "<C-a>", { desc = "Increment number" }) -- increment
keymap.set("n", "<leader>-", "<C-x>", { desc = "Decrement number" }) -- decrement

-- move the current line or the selected ones, as far as the file goes, and reindent.
-- `:move` and `=` leave the registers, and so the clipboard, alone
local function move_lines(direction)
	local count = vim.v.count1
	local visual = vim.fn.mode():find("^[vV\22]") ~= nil
	local row, col = unpack(vim.api.nvim_win_get_cursor(0))
	local first, last = row, row
	if visual then
		local other = vim.fn.line("v")
		first, last = math.min(row, other), math.max(row, other)
		vim.cmd("normal! \27") -- sets '< and '>, for gv below
	end
	-- the line to put them after
	local stay = direction > 0 and last or first - 1
	local target = math.max(0, math.min(vim.fn.line("$"), stay + direction * count))
	if target ~= stay and vim.bo.modifiable then
		vim.cmd(("silent %d,%dmove %d"):format(first, last, target))
		local shift = target - stay
		local indent = vim.fn.indent(row + shift)
		-- without indent rules `=` would indent prose as if it were C
		if vim.bo.indentexpr ~= "" or vim.bo.cindent or vim.bo.lisp then
			vim.cmd(("silent keepjumps normal! %dG=%dG"):format(first + shift, last + shift))
		end
		col = math.max(0, col + vim.fn.indent(row + shift) - indent)
		row = row + shift
	end
	if visual then
		vim.cmd("normal! gv")
	else
		vim.api.nvim_win_set_cursor(0, { row, col })
	end
end
-- ∆ and ˚ are what Option+j and Option+k type on macOS in a terminal that doesn't send
-- Option as Alt, as iTerm, Terminal and Rex don't by default
for _, key in ipairs({ "<A-j>", "∆" }) do
	keymap.set({ "n", "i", "x" }, key, function()
		move_lines(1)
	end, { desc = "Move line or selection down" })
end
for _, key in ipairs({ "<A-k>", "˚" }) do
	keymap.set({ "n", "i", "x" }, key, function()
		move_lines(-1)
	end, { desc = "Move line or selection up" })
end

-- keep the selection to indent again
keymap.set("x", "<", "<gv", { desc = "Indent left and reselect" })
keymap.set("x", ">", ">gv", { desc = "Indent right and reselect" })

-- next/previous error, past the warnings that ]d / [d stop at (their float opens here
-- too: jump.on_jump in plugins/lsp/lspconfig.lua)
local function jump_to_error(count)
	return function()
		vim.diagnostic.jump({ count = count, severity = vim.diagnostic.severity.ERROR })
	end
end
keymap.set("n", "]e", jump_to_error(1), { desc = "Go to next error" })
keymap.set("n", "[e", jump_to_error(-1), { desc = "Go to previous error" })

-- close the file but keep its split; asks first if it has unsaved changes
keymap.set("n", "<leader>q", function()
	-- not the file tree, a terminal or a panel: those are no files
	if vim.bo.buftype ~= "nofile" and vim.bo.buftype ~= "terminal" and vim.bo.buftype ~= "prompt" then
		-- silent: after "Yes", the message of the write would wait for an Enter
		vim.cmd("silent lua Snacks.bufdelete()")
	end
end, { desc = "Close file, keep split" })

-- window management
keymap.set("n", "<leader>sv", "<C-w>v", { desc = "Split window vertically" }) -- split window vertically
keymap.set("n", "<leader>sh", "<C-w>s", { desc = "Split window horizontally" }) -- split window horizontally
keymap.set("n", "<leader>se", "<C-w>=", { desc = "Make splits equal size" }) -- make split windows equal width & height
keymap.set("n", "<leader>sx", "<cmd>close<CR>", { desc = "Close current split" }) -- close current split window

keymap.set("n", "<leader>to", "<cmd>tabnew<CR>", { desc = "Open new tab" }) -- open new tab
keymap.set("n", "<leader>tx", "<cmd>tabclose<CR>", { desc = "Close current tab" }) -- close current tab
keymap.set("n", "<leader>tn", "<cmd>tabn<CR>", { desc = "Go to next tab" }) --  go to next tab
keymap.set("n", "<leader>tp", "<cmd>tabp<CR>", { desc = "Go to previous tab" }) --  go to previous tab
keymap.set("n", "<leader>tf", "<cmd>tabnew %<CR>", { desc = "Open current buffer in new tab" }) --  move current buffer to new tab


-- notes (vault and daily notes: lua/distky/notes/init.lua; links and backlinks come
-- from markdown-oxide: gd follows a link, gR lists backlinks, K previews)
local function notes(fn, ...)
	local args = { ... }
	return function()
		require("distky.notes")[fn](unpack(args))
	end
end
keymap.set("n", "<leader>zt", notes("open_daily", 0), { desc = "Today's note" })
keymap.set("n", "<leader>zy", notes("open_daily", -1), { desc = "Yesterday's note" })
keymap.set("n", "<leader>zT", notes("open_daily", 1), { desc = "Tomorrow's note" })
keymap.set("n", "<leader>za", notes("task"), { desc = "Add a task to today's note" })
keymap.set("n", "<leader>zn", notes("new"), { desc = "New note" })
keymap.set("n", "<leader>zf", notes("find"), { desc = "Find notes" })
keymap.set("n", "<leader>zs", notes("grep"), { desc = "Search notes" })
keymap.set("n", "<leader>zh", "<cmd>Telescope lsp_document_symbols<CR>", { desc = "Jump to heading in note" })
keymap.set("n", "<leader>zk", notes("tasks"), { desc = "Open tasks across notes" })
keymap.set("n", "<leader>zr", notes("rename"), { desc = "Rename note and update its links" })
keymap.set("n", "<leader>ze", notes("explore"), { desc = "Toggle file tree on the notes folder" })
keymap.set("n", "<leader>zj", notes("journal"), { desc = "Journal (index of daily notes)" })
keymap.set("n", "<leader>zi", notes("idea"), { desc = "Capture an idea into today's note" })
keymap.set("n", "<leader>zI", notes("ideas"), { desc = "List ideas across notes" })
keymap.set("n", "<leader>z#", notes("tags"), { desc = "List tags across notes" })
keymap.set("n", "<leader>zp", notes("plan"), { desc = "Plan: schedule something on a day/time" })
keymap.set("n", "<leader>zP", notes("agenda"), { desc = "Upcoming plans and deadlines" })
keymap.set("n", "<leader>zc", notes("clock"), { desc = "Start or stop the clock on a task" })
keymap.set("n", "<leader>zC", notes("times"), { desc = "Tracked time by task" })
