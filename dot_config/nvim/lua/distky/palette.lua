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
		-- what each color means; see INK in themes/render.py
		ink = {
			comment = "#9399B2",
			punctuation = "#9399B2",
			keyword = "#CBA6F7",
			operator = "#89DCEB",
			special = "#F5C2E7",
			func = "#89B4FA",
			func_builtin = "#FAB387",
			macro = "#F5C2E7",
			decorator = "#FAB387",
			type = "#F9E2AF",
			type_builtin = "#CBA6F7",
			module = "#F9E2AF",
			import = "#CDD6F4",
			string = "#A6E3A1",
			constant = "#FAB387",
			self = "#F38BA8",
			parameter = "#EBA0AC",
			field = "#B4BEFE",
			data_key = "#B4BEFE",
			tag = "#89B4FA",
			component = "#F5C2E7",
			tag_attribute = "#F9E2AF",
			tag_delimiter = "#94E2D5",
			css_property = "#89B4FA",
			css_variable = "#89B4FA",
			css_argument = "#EBA0AC",
			css_function = "#89B4FA",
			css_value = "#CDD6F4",
			css_operator = "#94E2D5",
			css_selector = "#F9E2AF",
			css_selector_mark = "#9399B2",
			css_pseudo = "#94E2D5",
			css_pseudo_mark = "#9399B2",
			markup = "#CDD6F4",
			strong = "#F38BA8",
			emphasis = "#F38BA8",
			math = "#89B4FA",
			heading = "#89B4FA",
			quote = "#F5C2E7",
			code = "#A6E3A1",
			list = "#94E2D5",
			link = "#89B4FA",
			accent = "#89B4FA",
			directory = "#89B4FA",
			match = "#89B4FA",
			info = "#89DCEB",
			hint = "#94E2D5",
			changed = "#89B4FA",
			ui_function = "#89B4FA",
			ui_keyword = "#CBA6F7",
			ui_name = "#F2CDCD",
			ui_number = "#FAB387",
			ui_constant = "#FAB387",
			ui_statement = "#CBA6F7",
			ui_operator = "#89DCEB",
			ui_special = "#F5C2E7",
			ui_title = "#89B4FA",
			command = "#FAB387",
			terminal = "#A6E3A1",
		},
		-- "css" when CSS's selectors are italic, "func" when functions are
		italic = "func",
		-- markdown headings, H1..H6
		heading = {
			"#F38BA8", "#FAB387", "#F9E2AF",
			"#A6E3A1", "#74C7EC", "#B4BEFE",
		},
		-- floats and menus
		menu = "#12121C",
		-- a surface below bg, and text on accents
		black = "#14141F",
		-- fainter than `selection`, so a selection shows on the cursor line
		cursorline = "#303042",
		-- inlay hints: text that isn't in the file, so on a tint and not like a comment
		inlay = {
			fg = "#7F849C",
			bg = "#313953",
		},
		-- code faded around the block at the cursor: fainter than a comment, still readable
		dim = "#515367",
		-- search matches, behind the text's own colors
		search = "#334454",
		-- the match the cursor is on
		search_current = "#644256",
		-- backgrounds that keep the text's own colors readable; `text` is the
		-- changed part of a changed line
		diff = {
			add = "#364143",
			change = "#2B3046",
			delete = "#493446",
			text = "#404E6F",
		},
		-- git signs of staged changes: the same colors, muted
		staged = {
			add = "#709473",
			change = "#5E78A8",
			delete = "#9E5F77",
		},
		-- markdown heading bars, H1..H6: each heading color tinted into the background
		heading_bg = {
			"#4D3649", "#4E3F42",
			"#4E494A", "#3C4947",
			"#314358", "#3F415C",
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
		-- what each color means; see INK in themes/render.py
		ink = {
			comment = "#7C7F93",
			punctuation = "#7C7F93",
			keyword = "#8839EF",
			operator = "#04A5E5",
			special = "#EA76CB",
			func = "#1E66F5",
			func_builtin = "#FE640B",
			macro = "#EA76CB",
			decorator = "#FE640B",
			type = "#DF8E1D",
			type_builtin = "#8839EF",
			module = "#DF8E1D",
			import = "#4C4F69",
			string = "#40A02B",
			constant = "#FE640B",
			self = "#D20F39",
			parameter = "#E64553",
			field = "#7287FD",
			data_key = "#7287FD",
			tag = "#1E66F5",
			component = "#EA76CB",
			tag_attribute = "#DF8E1D",
			tag_delimiter = "#179299",
			css_property = "#1E66F5",
			css_variable = "#1E66F5",
			css_argument = "#E64553",
			css_function = "#1E66F5",
			css_value = "#4C4F69",
			css_operator = "#179299",
			css_selector = "#DF8E1D",
			css_selector_mark = "#7C7F93",
			css_pseudo = "#179299",
			css_pseudo_mark = "#7C7F93",
			markup = "#4C4F69",
			strong = "#D20F39",
			emphasis = "#D20F39",
			math = "#1E66F5",
			heading = "#1E66F5",
			quote = "#EA76CB",
			code = "#40A02B",
			list = "#179299",
			link = "#1E66F5",
			accent = "#1E66F5",
			directory = "#1E66F5",
			match = "#1E66F5",
			info = "#04A5E5",
			hint = "#179299",
			changed = "#1E66F5",
			ui_function = "#1E66F5",
			ui_keyword = "#8839EF",
			ui_name = "#DD7878",
			ui_number = "#FE640B",
			ui_constant = "#FE640B",
			ui_statement = "#8839EF",
			ui_operator = "#04A5E5",
			ui_special = "#EA76CB",
			ui_title = "#1E66F5",
			command = "#FE640B",
			terminal = "#40A02B",
		},
		-- "css" when CSS's selectors are italic, "func" when functions are
		italic = "func",
		-- markdown headings, H1..H6
		heading = {
			"#D20F39", "#FE640B", "#DF8E1D",
			"#40A02B", "#209FB5", "#7287FD",
		},
		-- floats and menus
		menu = "#F5F7F9",
		-- a surface below bg, and text on accents
		black = "#E1E3E6",
		-- fainter than `selection`, so a selection shows on the cursor line
		cursorline = "#D8DBE3",
		-- inlay hints: text that isn't in the file, so on a tint and not like a comment
		inlay = {
			fg = "#72758B",
			bg = "#C9D8F5",
		},
		-- code faded around the block at the cursor: fainter than a comment, still readable
		dim = "#A4A7B5",
		-- search matches, behind the text's own colors
		search = "#C0E2F2",
		-- the match the cursor is on
		search_current = "#E7B6C4",
		-- backgrounds that keep the text's own colors readable; `text` is the
		-- changed part of a changed line
		diff = {
			add = "#D5E5D7",
			change = "#DAE3F5",
			delete = "#EBCFD9",
			text = "#B4CAF5",
		},
		-- git signs of staged changes: the same colors, muted
		staged = {
			add = "#6CB45E",
			change = "#5289F5",
			delete = "#D94868",
		},
		-- markdown heading bars, H1..H6: each heading color tinted into the background
		heading_bg = {
			"#E9C4CF", "#F2D5C6",
			"#ECDDCA", "#CCE1CD",
			"#C6E1E8", "#D6DCF7",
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
