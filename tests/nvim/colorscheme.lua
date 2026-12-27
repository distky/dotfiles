-- The colorscheme (colors/palette.lua), in both appearances.
-- Run from the repo root:  nvim --headless -l tests/nvim/colorscheme.lua
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
-- The runtimepath loader runs before package.path, so put the source tree first
-- or require() finds the deployed ~/.config/nvim copy instead.
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. package.path

local lazy = vim.fn.stdpath("data") .. "/lazy/"

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end

local function luminance(color)
	local sum = 0
	for i, weight in ipairs({ 0.2126, 0.7152, 0.0722 }) do
		local v = bit.band(bit.rshift(color, 24 - 8 * i), 255) / 255
		sum = sum + weight * (v <= 0.04045 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4)
	end
	return sum
end
local function contrast(a, b)
	a, b = luminance(a), luminance(b)
	return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05)
end
local function hl(name)
	return vim.api.nvim_get_hl(0, { name = name, link = false })
end

-- What Neovim and the plugins would otherwise color themselves
local themed = {
	"Added", "Changed", "CurSearch", "CursorLine", "Delimiter", "DiagnosticOk", "DiffAdd", "DiffChange", "DiffDelete",
	"DiffText", "FlashLabel", "GitSignsAddLn", "GitSignsChangeLn", "GitSignsDeleteLn", "LspInlayHint", "MasonBackdrop",
	"MasonHeader", "MasonHeaderSecondary", "MasonHighlight", "MasonHighlightBlock", "MasonHighlightBlockBold",
	"MasonHighlightBlockBoldSecondary", "MasonHighlightBlockSecondary", "MasonHighlightSecondary", "MasonMuted",
	"MasonMutedBlock", "MasonMutedBlockBold", "ModeMsg", "MoreMsg", "OkMsg", "Removed", "WinBar", "WinBarNC",
}
for _, sign in ipairs({ "Add", "Change", "Changedelete", "Delete", "Topdelete", "Untracked" }) do
	for _, part in ipairs({ "", "Nr", "Cul", "Ln" }) do
		table.insert(themed, "GitSignsStaged" .. sign .. part)
	end
end

for _, appearance in ipairs({ "dark", "light" }) do
	vim.o.background = appearance
	vim.cmd.colorscheme("palette")
	-- Mason's own groups load after the colorscheme and must not win
	if vim.uv.fs_stat(lazy .. "mason.nvim") then
		dofile(lazy .. "mason.nvim/lua/mason/ui/colors.lua")
	end
	local palette = require("distky.palette")[appearance]
	local bg, fg = tonumber(palette.bg:sub(2), 16), tonumber(palette.fg:sub(2), 16)

	local known = {}
	local function learn(colors)
		for _, value in pairs(colors) do
			if type(value) == "table" then
				learn(value)
			elseif value:match("^#%x+$") then
				known[tonumber(value:sub(2), 16)] = true
			end
		end
	end
	learn(palette)

	local foreign = {}
	for _, name in ipairs(themed) do
		local group = hl(name)
		for _, part in ipairs({ "fg", "bg", "sp" }) do
			if group[part] and not known[group[part]] then
				table.insert(foreign, name)
			end
		end
		if not (group.fg or group.bg) then
			table.insert(foreign, name .. " (unset)")
		end
	end
	check(appearance .. ": every group takes its colors from the palette", foreign, {})

	local faint = {}
	for _, name in ipairs({ "Search", "CurSearch", "FlashLabel", "MasonHeader", "MasonMutedBlock", "DiffAdd", "DiffChange", "DiffDelete", "DiffText", "CursorLine" }) do
		local group = hl(name)
		if contrast(group.fg or fg, group.bg) < 4.5 then
			table.insert(faint, name)
		end
	end
	check(appearance .. ": text on colored backgrounds is readable", faint, {})

	check(appearance .. ": a selection shows on the cursor line", hl("Visual").bg ~= hl("CursorLine").bg, true)
	local wrong = {}
	for name, meaning in pairs({
		["@keyword"] = "keyword", ["@operator"] = "operator", ["@function"] = "func", ["@type"] = "type",
		["@string"] = "string", ["@number"] = "constant", ["@variable.parameter"] = "parameter",
		["@property"] = "field", ["@module"] = "module", ["@tag"] = "tag", ["@tag.component"] = "component", ["@variable.import"] = "import",
	}) do
		if hl(name).fg ~= tonumber(palette.ink[meaning]:sub(2), 16) then
			table.insert(wrong, name)
		end
	end
	check(appearance .. ": code follows the palette's own mapping", wrong, {})
	check(appearance .. ": functions are italic only where the palette says so", hl("@function").italic or false, palette.italic == "func")
	check(appearance .. ": the current match stands out", hl("CurSearch").bg ~= hl("Search").bg, true)
	-- Colored text would look like another kind of symbol
	local reference = hl("LspReferenceText")
	check(appearance .. ": references keep the text's color", reference.fg, nil)
	check(appearance .. ": references show on the cursor line", reference.bg ~= nil and reference.bg ~= hl("CursorLine").bg, true)
	check(appearance .. ": a changed word shows in a changed line", hl("DiffText").bg ~= hl("DiffChange").bg, true)

	local headings = {}
	for level = 1, 6 do
		headings[level] = hl("@markup.heading." .. level .. ".markdown").fg == hl("RenderMarkdownH" .. level).fg
	end
	check(appearance .. ": raw markdown headings match the rendered ones", headings, { true, true, true, true, true, true })
	check(appearance .. ": decimals match whole numbers", hl("@number.float").fg, hl("@number").fg)
	check(appearance .. ": language servers keep treesitter's colors", {
		hl("@lsp.type.variable").fg,
		hl("@lsp.type.property").fg,
		hl("@lsp.type.macro").fg == hl("@function.macro").fg,
		hl("@lsp.typemod.function.defaultLibrary").fg == hl("@function.builtin").fg,
	}, { nil, nil, true, true })

	-- Relative to the unstaged sign, whose contrast is the palette's choice
	local lost = {}
	for _, sign in ipairs({ "Add", "Change", "Delete" }) do
		local staged, unstaged = hl("GitSignsStaged" .. sign).fg, hl("GitSigns" .. sign).fg
		if staged == unstaged or contrast(staged, bg) < 0.4 * contrast(unstaged, bg) then
			table.insert(lost, sign)
		end
	end
	check(appearance .. ": staged signs are muted but visible", lost, {})
end

print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
