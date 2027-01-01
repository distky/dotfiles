return {
	-- More to select after `a` and `i`: `cia` changes an argument, `daf` deletes a
	-- call, `ciq` changes any quotes, and each finds the next one on its own
	"nvim-mini/mini.ai",
	version = "*",
	event = "VeryLazy",
	opts = {
		n_lines = 500, -- how far to look
		mappings = {
			-- `an` and `in` are Neovim's own: grow and shrink the selection
			around_next = "aN",
			inside_next = "iN",
			around_last = "aL",
			inside_last = "iL",
		},
	},
}
