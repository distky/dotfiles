-- Neovim's own gc, with more comment strings by treesitter node, and uncommenting
-- of any of a language's styles
return {
	"folke/ts-comments.nvim",
	event = "VeryLazy",
	opts = {
		lang = {
			-- inside a tag Svelte takes //, and rejects <!-- -->
			svelte = { "<!-- %s -->", attribute = "// %s" },
		},
	},
}
