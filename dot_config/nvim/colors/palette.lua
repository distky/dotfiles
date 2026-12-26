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
})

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

-- Markdown headings: one color per level (dracula.nvim has a single heading
-- color); render-markdown.nvim's heading bars use the same colors on a tinted
-- background.
local heading = { palette.pink, palette.purple, palette.cyan, palette.green, palette.orange, palette.yellow }
for level, color in ipairs(heading) do
	groups["@markup.heading." .. level] = { fg = color, bold = true }
	groups["RenderMarkdownH" .. level] = { fg = color, bold = true }
	groups["RenderMarkdownH" .. level .. "Bg"] = { bg = palette.heading_bg[level] }
end

for name, spec in pairs(groups) do
	vim.api.nvim_set_hl(0, name, spec)
end
for i, color in ipairs(palette.terminal) do
	vim.g["terminal_color_" .. (i - 1)] = color
end
