-- Scratch buffers: a page for the folder, branch and file type at hand, saved by
-- itself. What <CR> runs is in scratch.lua.
return {
	"folke/snacks.nvim",
	opts = {
		-- at the top, so the output fits below
		styles = { scratch = { height = 0.55, row = 1 } },
	},
	keys = {
		{
			"<leader>.",
			function()
				require("distky.scratch").open()
			end,
			desc = "Scratch buffer: open or hide",
		},
		{
			"<leader>S",
			function()
				require("distky.scratch").select()
			end,
			desc = "Pick a scratch buffer",
		},
	},
}
