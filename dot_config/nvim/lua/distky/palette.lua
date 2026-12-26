-- Rendered by themes/render.py from themes/palette.toml; do not edit.
-- Colors for colors/palette.lua and lualine, keyed by 'background'.
return {
	dark = {
		name = "Catppuccin Mocha",
		fg = "#CDD6F4",
		bg = "#1E1E2E",
		comment = "#6C7086",
		selection = "#45475A",
		cyan = "#94E2D5",
		green = "#A6E3A1",
		orange = "#FAB387",
		pink = "#F5C2E7",
		purple = "#CBA6F7",
		red = "#F38BA8",
		yellow = "#F9E2AF",
		-- dracula.nvim's extra roles. Its `black` is both a surface below bg and
		-- text on accents; `white` is secondary text.
		bright_red = "#F38BA8",
		bright_green = "#A6E3A1",
		bright_yellow = "#F9E2AF",
		bright_blue = "#CBA6F7",
		bright_magenta = "#F5C2E7",
		bright_cyan = "#94E2D5",
		bright_white = "#FFFFFF",
		menu = "#12121C",
		visual = "#45475A",
		gutter_fg = "#55586C",
		nontext = "#45475A",
		white = "#CDD6F4",
		black = "#14141F",
		-- markdown heading bars, H1..H6: each heading color tinted into the background
		heading_bg = {
			"#4D4257", "#443C5A",
			"#384953", "#3C4947",
			"#4E3F42", "#4E494A",
		},
		-- :terminal colors 0-15, matching ghostty/kitty
		terminal = {
			"#45475A", "#F38BA8", "#A6E3A1", "#F9E2AF",
			"#CBA6F7", "#F5C2E7", "#94E2D5", "#CDD6F4",
			"#6C7086", "#F38BA8", "#A6E3A1", "#F9E2AF",
			"#CBA6F7", "#F5C2E7", "#94E2D5", "#FFFFFF",
		},
	},

	light = {
		name = "Catppuccin Latte",
		fg = "#4C4F69",
		bg = "#EFF1F5",
		comment = "#7C7F93",
		selection = "#BCC0CC",
		cyan = "#179299",
		green = "#40A02B",
		orange = "#FE640B",
		pink = "#EA76CB",
		purple = "#8839EF",
		red = "#D20F39",
		yellow = "#DF8E1D",
		-- dracula.nvim's extra roles. Its `black` is both a surface below bg and
		-- text on accents; `white` is secondary text.
		bright_red = "#D20F39",
		bright_green = "#40A02B",
		bright_yellow = "#DF8E1D",
		bright_blue = "#8839EF",
		bright_magenta = "#EA76CB",
		bright_cyan = "#179299",
		bright_white = "#EFF1F5",
		menu = "#F5F7F9",
		visual = "#BCC0CC",
		gutter_fg = "#A2A5B5",
		nontext = "#BCC0CC",
		white = "#4C4F69",
		black = "#E1E3E6",
		-- markdown heading bars, H1..H6: each heading color tinted into the background
		heading_bg = {
			"#EED8ED", "#DACCF4",
			"#C4DEE3", "#CCE1CD",
			"#F2D5C6", "#ECDDCA",
		},
		-- :terminal colors 0-15, matching ghostty/kitty
		terminal = {
			"#4C4F69", "#D20F39", "#40A02B", "#DF8E1D",
			"#8839EF", "#EA76CB", "#179299", "#4C4F69",
			"#7C7F93", "#D20F39", "#40A02B", "#DF8E1D",
			"#8839EF", "#EA76CB", "#179299", "#EFF1F5",
		},
	},
}
