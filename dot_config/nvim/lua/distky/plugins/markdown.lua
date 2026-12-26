-- Rendered markdown in the buffer: headings, checkboxes, bullets, code blocks,
-- [[wikilinks]]. The line under the cursor shows raw text, and insert mode
-- stays raw, so editing is never fighting the rendering.
return {
	"MeanderingProgrammer/render-markdown.nvim",
	ft = "markdown",
	dependencies = { "nvim-treesitter/nvim-treesitter", "nvim-tree/nvim-web-devicons" },
	opts = {
		render_modes = { "n", "c", "t" },
		-- heading bars span the window; code blocks hug their text
		heading = { sign = false, width = "full" },
		code = { sign = false, width = "block", left_pad = 1, right_pad = 1 },
		checkbox = { unchecked = { icon = "󰄱 " }, checked = { icon = "󰱒 " } },
	},
}
