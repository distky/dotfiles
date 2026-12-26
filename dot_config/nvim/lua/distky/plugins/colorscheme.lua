-- dracula.nvim supplies the highlight groups; colors/palette.lua applies
-- them with the palette for the current 'background'.
return {
	"Mofiqul/dracula.nvim",
	name = "dracula",
	lazy = false,
	priority = 1000,
	config = function()
		vim.cmd.colorscheme("palette")
	end,
}
