-- A note markdown-oxide just created is empty: give it the note template.
require("distky.notes").fill(vim.api.nvim_get_current_buf())

-- Markdown buffers fold by heading (treesitter) and start fully open.
-- zc/zo/za fold one section, zM/zR close/open everything.
vim.wo[0][0].foldmethod = "expr"
vim.wo[0][0].foldexpr = "v:lua.vim.treesitter.foldexpr()"
vim.wo[0][0].foldtext = "" -- keep the heading's own highlighting on the folded line
vim.wo[0][0].foldlevel = 99

-- Mark the continuation rows of a wrapped line, so they don't read as new lines.
vim.wo[0][0].showbreak = "↪ "

-- Fold to an outline: with treesitter folds, foldlevel N keeps headings up to
-- level N open and closes the sections below them.
local function map(lhs, rhs, desc)
	vim.keymap.set("n", lhs, rhs, { buffer = 0, desc = desc })
end
map("<leader>z2", function()
	vim.wo.foldlevel = 1
end, "Fold sections below level 2 headings")
map("<leader>z3", function()
	vim.wo.foldlevel = 2
end, "Fold sections below level 3 headings")
map("<leader>zu", function()
	vim.wo.foldlevel = 99
end, "Unfold everything")

-- Heading to heading. Plain search, so it works over folded sections too.
-- ]h / [h belong to gitsigns hunks.
map("]#", function()
	vim.fn.search("^#\\+ ", "W")
end, "Next heading")
map("[#", function()
	vim.fn.search("^#\\+ ", "bW")
end, "Previous heading")

map("<leader>zx", function()
	require("distky.notes").toggle_task()
end, "Toggle task checkbox")

map("<leader>zd", function()
	require("distky.notes").set_deadline()
end, "Set a task's deadline")
