-- The dark or light palette, whichever 'background' asks for.
-- Neovim reloads this file whenever 'background' changes, which it does on its
-- own when the terminal switches appearance.
--
-- Colors come from lua/distky/palette.lua (rendered from themes/palette.toml);
-- highlight groups come from dracula.nvim. dracula.nvim's own :colorscheme
-- forces background=dark, so this builds its groups directly instead.
local palette = require("distky.palette")[vim.o.background]

vim.cmd("highlight clear")
if vim.fn.exists("syntax_on") == 1 then
	vim.cmd("syntax reset")
end
vim.g.colors_name = "palette"

local groups = require("dracula.groups").setup({
	colors = palette,
	italic_comment = true,
	show_end_of_buffer = false,
}) --[[@as table<string, vim.api.keyset.highlight>]]

-- Transparent background: the terminal draws it.
for _, name in ipairs({ "Normal", "SignColumn", "NvimTreeNormal", "NvimTreeVertSplit", "NeoTreeNormal", "NeoTreeNormalNC" }) do
	if groups[name] then
		groups[name].bg = nil
	end
end
groups.NormalFloat = { fg = palette.fg, bg = palette.menu }
-- dracula.nvim draws IncSearch orange on comment, unreadable in the
-- light palette (both are mid-dark there); bg text reads in both appearances.
groups.IncSearch = { fg = palette.bg, bg = palette.comment }

groups.CurSearch = { fg = palette.bg, bg = palette.purple, bold = true }
groups.FlashLabel = { fg = palette.bg, bg = palette.red, bold = true }

groups.CursorLine = { bg = palette.cursorline }
groups.LspInlayHint = { fg = palette.comment, italic = true }
groups.WinBar = { fg = palette.fg, bold = true }
groups.WinBarNC = { fg = palette.comment }

-- dracula.nvim leaves these to Neovim, whose defaults aren't in the palette.
groups.Delimiter = { fg = palette.fg }
groups.ModeMsg = { fg = palette.fg, bold = true }
groups.MoreMsg = { fg = palette.cyan }
groups.OkMsg = { fg = palette.green }
groups.DiagnosticOk = { fg = palette.green }
groups.DiagnosticUnderlineOk = { sp = palette.green, underline = true }
groups.DiagnosticDeprecated = { sp = palette.red, strikethrough = true }
groups.Added = { fg = palette.green }
groups.Changed = { fg = palette.cyan }
groups.Removed = { fg = palette.red }

groups["@number.float"] = { fg = palette.purple } -- like @number

-- Language servers' tokens are drawn over treesitter's. Leave these empty, or
-- `self`, constants and fields change color when a server attaches.
groups["@lsp.type.variable"] = {}
groups["@lsp.type.property"] = {}
groups["@lsp.type.macro"] = { link = "@function.macro" }
groups["@lsp.typemod.function.defaultLibrary"] = { link = "@function.builtin" }
groups["@lsp.typemod.function.builtin"] = { link = "@function.builtin" }

-- Diffs: tinted lines that keep their syntax colors.
groups.DiffAdd = { bg = palette.diff.add }
groups.DiffChange = { bg = palette.diff.change }
groups.DiffDelete = { bg = palette.diff.delete }
groups.DiffText = { bg = palette.diff.text, bold = true }

-- gitsigns: muted signs for what is staged. It would darken the colors itself,
-- which is too faint to see in one appearance or the other.
for sign, kind in pairs({
	Add = "add",
	Untracked = "add",
	Change = "change",
	Changedelete = "change",
	Delete = "delete",
	Topdelete = "delete",
}) do
	for _, part in ipairs({ "", "Nr", "Cul" }) do
		groups["GitSignsStaged" .. sign .. part] = { fg = palette.staged[kind] }
	end
	groups["GitSigns" .. sign .. "Ln"] = { bg = palette.diff[kind] }
	groups["GitSignsStaged" .. sign .. "Ln"] = { bg = palette.diff[kind] }
end

-- Mason sets fixed colors, once: they were gone after an appearance change.
local function block(color)
	return { fg = palette.bg, bg = color }
end
local function bold_block(color)
	return { fg = palette.bg, bg = color, bold = true }
end
groups.MasonBackdrop = { bg = palette.black }
groups.MasonHeader = bold_block(palette.purple)
groups.MasonHeaderSecondary = bold_block(palette.cyan)
groups.MasonHeading = { bold = true }
groups.MasonHighlight = { fg = palette.cyan }
groups.MasonHighlightBlock = block(palette.cyan)
groups.MasonHighlightBlockBold = bold_block(palette.cyan)
groups.MasonHighlightSecondary = { fg = palette.purple }
groups.MasonHighlightBlockSecondary = block(palette.purple)
groups.MasonHighlightBlockBoldSecondary = bold_block(palette.purple)
groups.MasonMuted = { fg = palette.comment }
groups.MasonMutedBlock = { fg = palette.fg, bg = palette.cursorline }
groups.MasonMutedBlockBold = { fg = palette.fg, bg = palette.cursorline, bold = true }

-- Markdown headings: one color per level (dracula.nvim has a single heading
-- color); render-markdown.nvim's heading bars use the same colors on a tinted
-- background.
local heading = { palette.pink, palette.purple, palette.cyan, palette.green, palette.orange, palette.yellow }
for level, color in ipairs(heading) do
	groups["@markup.heading." .. level] = { fg = color, bold = true }
	-- dracula.nvim has its own for markdown, which would win
	groups["@markup.heading." .. level .. ".markdown"] = { fg = color, bold = true }
	groups["RenderMarkdownH" .. level] = { fg = color, bold = true }
	groups["RenderMarkdownH" .. level .. "Bg"] = { bg = palette.heading_bg[level] }
end

for name, spec in pairs(groups) do
	vim.api.nvim_set_hl(0, name, spec)
end
for i, color in ipairs(palette.terminal) do
	vim.g["terminal_color_" .. (i - 1)] = color
end
