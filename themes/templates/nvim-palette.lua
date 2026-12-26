	{{appearance}} = {
		name = "{{name}}",
		fg = "{{fg}}",
		bg = "{{bg}}",
		comment = "{{comment}}",
		selection = "{{selection}}",
		cyan = "{{cyan}}",
		green = "{{green}}",
		orange = "{{orange}}",
		pink = "{{pink}}",
		purple = "{{purple}}",
		red = "{{red}}",
		yellow = "{{yellow}}",
		-- dracula.nvim's extra roles. Its `black` is both a surface below bg and
		-- text on accents; `white` is secondary text.
		bright_red = "{{red}}",
		bright_green = "{{green}}",
		bright_yellow = "{{yellow}}",
		bright_blue = "{{purple}}",
		bright_magenta = "{{pink}}",
		bright_cyan = "{{cyan}}",
		bright_white = "{{ansi_bright_white}}",
		menu = "{{mix(bg, void, 0.4)}}",
		visual = "{{selection}}",
		gutter_fg = "{{mix(comment, selection, 0.59)}}",
		nontext = "{{selection}}",
		white = "{{fg}}",
		black = "{{mix(bg, black, pick(0.33, 0.06))}}",
		-- fainter than `selection`, so a selection shows on the cursor line
		cursorline = "{{mix(bg, selection, 0.45)}}",
		-- backgrounds that keep the text's own colors readable; `text` is the
		-- changed part of a changed line
		diff = {
			add = "{{mix(bg, green, pick(0.18, 0.15))}}",
			change = "{{mix(bg, cyan, pick(0.12, 0.1))}}",
			delete = "{{mix(bg, red, pick(0.2, 0.15))}}",
			text = "{{mix(bg, cyan, pick(0.32, 0.28))}}",
		},
		-- git signs of staged changes: the same colors, muted
		staged = {
			add = "{{mix(bg, green, pick(0.6, 0.75))}}",
			change = "{{mix(bg, cyan, pick(0.6, 0.75))}}",
			delete = "{{mix(bg, red, pick(0.6, 0.75))}}",
		},
		-- markdown heading bars, H1..H6: each heading color tinted into the background
		heading_bg = {
			"{{mix(bg, pink, pick(0.22, 0.2))}}", "{{mix(bg, purple, pick(0.22, 0.2))}}",
			"{{mix(bg, cyan, pick(0.22, 0.2))}}", "{{mix(bg, green, pick(0.22, 0.2))}}",
			"{{mix(bg, orange, pick(0.22, 0.2))}}", "{{mix(bg, yellow, pick(0.22, 0.2))}}",
		},
		-- :terminal colors 0-15, matching ghostty/kitty
		terminal = {
			"{{ansi_black}}", "{{red}}", "{{green}}", "{{yellow}}",
			"{{purple}}", "{{pink}}", "{{cyan}}", "{{ansi_white}}",
			"{{ansi_bright_black}}", "{{red}}", "{{green}}", "{{yellow}}",
			"{{purple}}", "{{pink}}", "{{cyan}}", "{{ansi_bright_white}}",
		},
	},
