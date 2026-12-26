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


-- notes (vault and daily notes: lua/distky/notes.lua; links and backlinks come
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
