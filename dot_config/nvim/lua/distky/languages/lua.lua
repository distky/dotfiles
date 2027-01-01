-- Lua (Neovim config). Neovim API types come from lazydev.nvim in lsp/lspconfig.lua.
return {
	servers = {
		lua_ls = {
			settings = {
				Lua = {
					workspace = { checkThirdParty = false },
					doc = { privateName = { "^_" } },
					completion = {
						callSnippet = "Replace",
					},
					-- shown with <leader>uh
					hint = {
						enable = true,
						setType = false,
						paramType = true,
						paramName = "Disable",
						semicolon = "Disable",
						arrayIndex = "Disable",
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
