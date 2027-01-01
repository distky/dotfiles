vim.cmd("let g:netrw_liststyle = 3")

local opt = vim.o

-- line numbers
opt.relativenumber = true -- show relative line numbers
opt.number = true -- shows absolute line number on cursor line (when relative number is on)

-- tabs & indentation
opt.tabstop = 2 -- 2 spaces for tabs (prettier default)
opt.shiftwidth = 2 -- 2 spaces for indent width
opt.expandtab = true -- expand tab to spaces
opt.autoindent = true -- copy indent from current line when starting new one

-- line wrapping
opt.wrap = true -- wrap long lines on screen (the file isn't changed)
opt.linebreak = true -- break between words, not in the middle of one
opt.breakindent = true -- wrapped lines keep the line's indent

-- search settings
opt.ignorecase = true -- ignore case when searching
opt.smartcase = true -- if you include mixed case in your search, assumes you want case-sensitive

-- cursor line
opt.cursorline = true -- highlight the current cursor line

-- appearance

-- turn on termguicolors for nightfly colorscheme to work
-- (have to use iterm2 or any other true color terminal)
opt.termguicolors = true
-- 'background' is left unset so Neovim follows the terminal (light or dark);
-- colors/palette.lua picks the dark or light palette from it.
opt.signcolumn = "yes" -- show sign column so that text doesn't shift

-- backspace
opt.backspace = "indent,eol,start" -- allow backspace on indent, end of line or insert mode start position

-- clipboard
vim.opt.clipboard:append("unnamedplus") -- use system clipboard as default register

-- split windows
opt.splitright = true -- split vertical window to the right
opt.splitbelow = true -- split horizontal window to the bottom

-- scrolling
opt.scrolloff = 4 -- keep lines visible above and below the cursor

-- turn off swapfile
opt.swapfile = false

-- losing work
opt.undofile = true -- keep undo history after a file is closed
opt.confirm = true -- ask to save instead of failing, for example on :q
