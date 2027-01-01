-- Our colorscheme: the dark or light palette, whichever 'background' asks for.
-- Neovim reloads this file whenever 'background' changes, which it does on its
-- own when the terminal switches appearance.
--
-- The palette (lua/distky/palette.lua, rendered from themes/palette.toml) says
-- which colors there are, and its `ink` what each one means in code: a palette
-- brings its own mapping. Neovim and most plugins link their groups to a few
-- basic ones (`:help highlight-groups`, `:help group-name`), so this sets those
-- and only the others whose default doesn't fit.
local palette = require("distky.palette")[vim.o.background]

local ink = setmetatable({
	text = palette.fg,
	quiet = palette.comment, -- line numbers, hints
	faint = palette.selection, -- barely there: whitespace, separators
}, { __index = palette.ink })
-- Without a color of its own, italic text in a heading keeps the heading's
local emphasis = ink.emphasis ~= ink.text and ink.emphasis or nil
-- Backgrounds, from lowest to highest
local surface = {
	raised = palette.menu,
	line = palette.cursorline,
	selected = palette.selection,
}

---Text in the background's color on a block of `color`.
local function block(color)
	return { fg = palette.bg, bg = color }
end
local function bold_block(color)
	return { fg = palette.bg, bg = color, bold = true }
end

vim.cmd("highlight clear")
if vim.fn.exists("syntax_on") == 1 then
	vim.cmd("syntax reset")
end
vim.g.colors_name = "palette"

-- A string links to that group.
---@type table<string, string|vim.api.keyset.highlight>
local groups = {
	-- Neovim's basic groups. Panels (Lazy, which-key, Trouble, the dashboard)
	-- color themselves with these, so they have their own colors; code uses the
	-- treesitter groups below, and these only where there is no parser.
	Comment = { fg = ink.comment, italic = true },
	Constant = { fg = ink.ui_constant },
	Number = { fg = ink.ui_number },
	Boolean = "Keyword",
	String = { fg = ink.string },
	Character = { fg = ink.ui_special },
	Identifier = { fg = ink.ui_name },
	Function = { fg = ink.ui_function },
	Statement = { fg = ink.ui_statement },
	Keyword = { fg = ink.ui_keyword },
	Operator = { fg = ink.ui_operator },
	PreProc = "Constant",
	Special = { fg = ink.ui_special, italic = true },
	Type = { fg = ink.type },
	StorageClass = "Statement",
	Delimiter = { fg = ink.punctuation },
	Underlined = { fg = ink.link, underline = true },
	Title = { fg = ink.ui_title },
	Todo = { fg = palette.yellow, bold = true },
	Error = { fg = palette.red },

	-- Code: treesitter. A capture without a group takes its parent's, so
	-- @function.method is drawn as @function.
	["@variable"] = { fg = ink.text },
	["@variable.parameter"] = { fg = ink.parameter, italic = true },
	["@variable.parameter.builtin"] = "@variable.parameter",
	["@variable.import"] = { fg = ink.import }, -- see after/queries
	["@variable.member"] = { fg = ink.field },
	["@property"] = { fg = ink.field },
	["@property.json"] = { fg = ink.data_key }, -- jsonc too
	["@property.yaml"] = "@property.json",
	["@module"] = { fg = ink.module },
	["@constant"] = { fg = ink.constant },
	["@constant.builtin"] = "@constant",
	["@number"] = "@constant",
	["@number.float"] = "@constant",
	["@boolean"] = "@constant",
	["@character"] = "@constant",
	["@character.special"] = "@string.special",
	["@string"] = { fg = ink.string },
	["@string.special"] = { fg = ink.special },
	["@string.escape"] = "@string.special",
	["@string.regexp"] = "@string.special",
	["@punctuation.special"] = "@string.special",
	["@keyword"] = { fg = ink.keyword },
	["@label"] = "@keyword",
	["@operator"] = { fg = ink.operator },
	["@function"] = { fg = ink.func, italic = palette.italic == "func" },
	["@type"] = { fg = ink.type },
	["@constructor"] = "@type",
	["@attribute"] = { fg = ink.decorator },
	["@attribute.builtin"] = "@attribute",
	["@function.macro"] = { fg = ink.macro },
	["@tag"] = { fg = ink.tag },
	["@tag.builtin"] = "@tag",
	["@tag.component"] = { fg = ink.component }, -- see after/queries
	["@tag.attribute"] = { fg = ink.tag_attribute },
	["@tag.delimiter"] = { fg = ink.tag_delimiter },
	-- What the language itself provides is italic
	["@variable.builtin"] = { fg = ink.self, italic = true }, -- self, this
	["@function.builtin"] = { fg = ink.func_builtin, italic = true },
	["@type.builtin"] = { fg = ink.type_builtin, italic = true },
	["@module.builtin"] = { fg = ink.module, italic = true },

	-- CSS, also in Svelte's <style>; see after/queries
	["@property.css"] = { fg = ink.css_property },
	["@property.vendor.css"] = { fg = ink.css_property, italic = true },
	["@variable.definition.css"] = { fg = ink.css_variable },
	["@variable.argument.css"] = { fg = ink.css_argument },
	["@function.css"] = { fg = ink.css_function, italic = palette.italic == "func" },
	["@constant.builtin.css"] = { fg = ink.css_value },
	["@operator.css"] = { fg = ink.css_operator },
	["@keyword.operator.css"] = "@operator.css",
	["@type.css"] = { fg = ink.css_selector, italic = palette.italic == "css" },
	["@constant.css"] = "@type.css",
	["@tag.attribute.css"] = "@type.css",
	["@attribute.css"] = { fg = ink.css_pseudo, italic = palette.italic == "css" },
	["@punctuation.selector.css"] = { fg = ink.css_selector_mark },
	["@punctuation.pseudo.css"] = { fg = ink.css_pseudo_mark },

	-- Prose
	["@markup"] = { fg = ink.markup },
	["@markup.strong"] = { fg = ink.strong, bold = true },
	["@markup.italic"] = { fg = emphasis, italic = true },
	["@markup.raw"] = { fg = ink.code },
	["@markup.math"] = { fg = ink.math },
	["@markup.heading"] = { fg = ink.heading, bold = true },
	["@markup.quote"] = { fg = ink.quote },
	["@markup.list"] = { fg = ink.list },

	-- Language servers' tokens are drawn over treesitter's. Leave variable and
	-- property empty, or `self` and constants change color when a server attaches.
	["@lsp.type.variable"] = {},
	["@lsp.type.property"] = {},
	["@lsp.type.modifier"] = "@keyword",
	["@lsp.type.macro"] = "@function.macro",
	["@lsp.typemod.function.builtin"] = "@function.builtin",
	["@lsp.typemod.function.defaultLibrary"] = "@function.builtin",

	-- Language servers. References to the symbol under the cursor link to Visual.
	LspInlayHint = palette.inlay,
	LspCodeLens = "Comment",
	SnacksDim = { fg = palette.dim }, -- not its default, which looks like a comment
	DiagnosticDeprecated = { sp = palette.red, strikethrough = true },

	-- The window. Normal and SignColumn have no background: the terminal draws it.
	Normal = { fg = ink.text },
	SignColumn = {},
	LineNr = { fg = ink.quiet },
	CursorLineNr = { fg = ink.text, bold = true },
	CursorLine = { bg = surface.line },
	CursorColumn = "CursorLine",
	ColorColumn = "CursorLine",
	Cursor = { reverse = true },
	Visual = { bg = surface.selected },
	MatchParen = { bg = surface.selected, bold = true },
	Folded = { fg = ink.quiet, bg = surface.line },
	Conceal = { fg = ink.quiet },
	NonText = { fg = ink.faint },
	SpecialKey = "NonText",
	ComplHint = "Comment",
	EndOfBuffer = { fg = palette.bg }, -- hidden
	Directory = { fg = ink.directory },
	QuickFixLine = { bg = surface.selected, bold = true },

	-- Search: CurSearch is the match the cursor is on
	Search = { bg = palette.search },
	CurSearch = { fg = ink.text, bg = palette.search_current, bold = true },

	-- Around the window
	WinSeparator = { fg = ink.faint },
	WinBar = { fg = ink.text, bold = true },
	WinBarNC = { fg = ink.quiet },
	StatusLine = { fg = ink.text, bg = surface.selected },
	StatusLineNC = { fg = ink.quiet, bg = surface.line },
	TabLineFill = { bg = surface.raised },
	TabLine = { fg = ink.quiet, bg = surface.raised },
	TabLineSel = { fg = ink.accent, bold = true },

	-- Floating panels and menus
	NormalFloat = { fg = ink.text, bg = surface.raised },
	FloatBorder = { fg = ink.text },
	FloatTitle = "Title",
	Pmenu = { fg = ink.text, bg = surface.raised }, -- no link: plugins copy its colors
	PmenuSel = { fg = ink.text, bg = surface.selected },
	PmenuSbar = { bg = palette.bg },
	PmenuThumb = { bg = surface.selected },
	PmenuMatch = { bold = true },
	PmenuMatchSel = "PmenuMatch",

	-- Messages
	ModeMsg = { fg = ink.text, bold = true },
	MoreMsg = { fg = ink.info },
	Question = { fg = ink.info },
	OkMsg = { fg = palette.green },
	WarningMsg = { fg = palette.yellow },
	ErrorMsg = { fg = palette.red },

	-- Diffs: tinted lines that keep their syntax colors
	DiffAdd = { bg = palette.diff.add },
	DiffChange = { bg = palette.diff.change },
	DiffDelete = { bg = palette.diff.delete },
	DiffText = { bg = palette.diff.text, bold = true },
	Added = { fg = palette.green },
	Changed = { fg = ink.changed },
	Removed = { fg = palette.red },

	-- gitsigns
	GitSignsAdd = "Added",
	GitSignsChange = "Changed",
	GitSignsDelete = "Removed",
	GitSignsCurrentLineBlame = "Comment",

	-- telescope
	TelescopeNormal = { fg = ink.text, bg = palette.bg },
	TelescopeBorder = { fg = ink.quiet },
	TelescopeTitle = "TelescopeNormal",
	-- a light palette's accents are too close to its text to stand out as text
	TelescopeMatching = vim.o.background == "dark" and { fg = ink.match }
		or { fg = ink.text, bg = palette.diff.text, bold = true },
	TelescopeMultiSelection = { fg = ink.accent, bg = surface.selected },
	TelescopePromptPrefix = { fg = ink.accent },
	TelescopePromptCounter = { fg = ink.quiet },
	TelescopeResultsDiffAdd = "Added",
	TelescopeResultsDiffChange = "Changed",
	TelescopeResultsDiffDelete = "Removed",
	TelescopeResultsDiffUntracked = "Comment",

	-- nvim-tree: only a folder's icon is colored, or the tree is all one color
	NvimTreeFolderIcon = { fg = ink.accent },
	NvimTreeFolderName = { fg = ink.text },
	NvimTreeOpenedFolderName = "NvimTreeFolderName",
	NvimTreeSymlinkFolderName = "NvimTreeFolderName",
	NvimTreeEmptyFolderName = { fg = ink.quiet },
	NvimTreeRootFolder = { fg = ink.text, bold = true },
	NvimTreeSpecialFile = { fg = palette.pink, underline = true },
	NvimTreeImageFile = { fg = palette.pink },
	NvimTreeIndentMarker = "NonText",
	NvimTreeWindowPicker = bold_block(ink.accent),
	NvimTreeGitNewIcon = "Added",
	NvimTreeGitStagedIcon = "Added",
	NvimTreeGitDirtyIcon = "Changed",
	NvimTreeGitRenamedIcon = "Changed",
	NvimTreeGitDeletedIcon = "Removed",
	NvimTreeGitMergeIcon = "DiagnosticWarn",

	-- bufferline
	BufferLineFill = "TabLineFill",
	BufferLineSeparator = { fg = surface.raised },
	BufferLineIndicatorSelected = { fg = ink.accent },

	-- blink.cmp
	BlinkCmpLabel = { fg = ink.text, bg = palette.bg },
	BlinkCmpLabelDeprecated = "BlinkCmpLabel",
	BlinkCmpLabelMatch = { fg = ink.match, bg = palette.bg },
	BlinkCmpKind = "BlinkCmpLabel",

	-- lazy.nvim: where it borrows a code group or the search's
	LazyH1 = block(ink.quiet),
	LazyCommit = { fg = ink.ui_statement },
	LazySpecial = "Special",
	LazyReasonRequire = "Number",
	LazyReasonStart = "Number",
	LazyDir = { fg = ink.ui_number, bold = true },
	LazyUrl = "LazyDir",

	-- nvim-dap-view
	NvimDapViewTab = { fg = ink.quiet },
	NvimDapViewTabSelected = { fg = ink.text },
	NvimDapViewTabFill = { bg = palette.bg },
	NvimDapViewThreadStopped = { fg = palette.pink },

	-- trouble
	TroubleCount = { fg = ink.text },

	-- render-markdown.nvim
	RenderMarkdownCode = { bg = surface.selected },
	RenderMarkdownCodeInfo = { fg = ink.ui_keyword },

	-- flash
	FlashLabel = bold_block(palette.red),
}

for severity, color in pairs({
	Error = palette.red,
	Warn = palette.yellow,
	Info = ink.info,
	Hint = ink.hint,
	Ok = palette.green,
}) do
	groups["Diagnostic" .. severity] = { fg = color }
	groups["DiagnosticUnderline" .. severity] = { sp = color, undercurl = true }
end

for mistake, color in pairs({
	Bad = palette.red,
	Cap = palette.yellow,
	Local = palette.cyan,
	Rare = palette.purple,
}) do
	groups["Spell" .. mistake] = { sp = color, undercurl = true }
end

-- blink.cmp: a completion's kind looks like the code it would insert. Kinds not
-- listed (variables, files) are plain text.
for group, kinds in pairs({
	["@function"] = { "Function", "Method" },
	["@variable.member"] = { "Field", "Property" },
	["@type"] = { "Class", "Constructor", "Enum", "Interface", "Module", "Struct", "TypeParameter" },
	["@constant"] = { "Constant", "EnumMember", "Unit", "Value" },
	["@keyword"] = { "Keyword", "Operator", "Snippet" },
}) do
	for _, kind in ipairs(kinds) do
		groups["BlinkCmpKind" .. kind] = group
	end
end

-- mini.icons' groups, which which-key colors its icons with
for name, color in pairs({
	Azure = palette.cyan,
	Blue = ink.accent,
	Cyan = palette.cyan,
	Green = palette.green,
	Grey = palette.fg,
	Orange = palette.orange,
	Purple = palette.purple,
	Red = palette.red,
	Yellow = palette.yellow,
}) do
	groups["MiniIcons" .. name] = { fg = color }
end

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

-- Markdown headings: one color per level. render-markdown.nvim's heading bars
-- use the same colors on a tinted background.
for level, color in ipairs(palette.heading) do
	groups["@markup.heading." .. level] = { fg = color, bold = true }
	groups["RenderMarkdownH" .. level] = { fg = color, bold = true }
	groups["RenderMarkdownH" .. level .. "Bg"] = { bg = palette.heading_bg[level] }
end

for name, spec in pairs(groups) do
	if type(spec) == "string" then
		spec = { link = spec }
	end
	vim.api.nvim_set_hl(0, name, spec)
end
for i, color in ipairs(palette.terminal) do
	vim.g["terminal_color_" .. (i - 1)] = color
end
