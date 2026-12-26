-- Lua (Neovim config). Neovim API types come from lazydev.nvim in lsp/lspconfig.lua.
return {
	servers = {
		lua_ls = {
			settings = {
				Lua = {
					completion = {
						callSnippet = "Replace",
					},
				},
			},
		},
	},
	formatters = {
		lua = { "stylua" },
	},
	parsers = { "lua" },
	mason = { "stylua" },
}
