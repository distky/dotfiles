-- The LSP layer: starts every language server declared by the language packs
-- (lua/distky/languages/), applies their overrides, and sets the keymaps every
-- consumer gets on LspAttach. Mason only installs servers.

return {
	{
		"neovim/nvim-lspconfig",
		event = { "BufReadPre", "BufNewFile" },
		dependencies = {
			"saghen/blink.cmp",
			"mfussenegger/nvim-jdtls", -- see java.lua
			{ "antosha417/nvim-lsp-file-operations", config = true },
		},
		config = function()
			local languages = require("distky.languages") -- here: reading the packs can wait for a file
			local keymap = vim.keymap -- for conciseness
			vim.api.nvim_create_autocmd("LspAttach", {
				group = vim.api.nvim_create_augroup("UserLspConfig", {}),
				callback = function(ev)
					-- Buffer local mappings.
					-- See `:help vim.lsp.*` for documentation on any of the below functions
					local opts = { buffer = ev.buf, silent = true }

					-- set keybinds
					opts.desc = "Show LSP references"
					keymap.set("n", "gR", "<cmd>Telescope lsp_references<CR>", opts) -- show definition, references

					opts.desc = "Go to declaration"
					keymap.set("n", "gD", vim.lsp.buf.declaration, opts) -- go to declaration

					opts.desc = "Show LSP definitions"
					keymap.set("n", "gd", "<cmd>Telescope lsp_definitions<CR>", opts) -- show lsp definitions

					opts.desc = "Show LSP implementations"
					keymap.set("n", "gi", "<cmd>Telescope lsp_implementations<CR>", opts) -- show lsp implementations

					opts.desc = "Show LSP type definitions"
					keymap.set("n", "gt", "<cmd>Telescope lsp_type_definitions<CR>", opts) -- show lsp type definitions

					opts.desc = "Find class/symbol in project"
					keymap.set("n", "<leader>fw", "<cmd>Telescope lsp_dynamic_workspace_symbols<CR>", opts) -- jump to a class by name

					opts.desc = "Find symbol in file"
					keymap.set("n", "<leader>fo", "<cmd>Telescope lsp_document_symbols<CR>", opts) -- jump to a method or field in this file

					opts.desc = "See available code actions"
					keymap.set({ "n", "v" }, "<leader>ca", vim.lsp.buf.code_action, opts) -- see available code actions, in visual mode will apply to selection

					opts.desc = "Smart rename"
					keymap.set("n", "<leader>rn", require("distky.notes").smart_rename, opts) -- smart rename (notes vault aware)

					opts.desc = "Show buffer diagnostics"
					keymap.set("n", "<leader>D", "<cmd>Telescope diagnostics bufnr=0<CR>", opts) -- show  diagnostics for file

					opts.desc = "Show line diagnostics"
					keymap.set("n", "<leader>d", vim.diagnostic.open_float, opts) -- show diagnostics for line

					opts.desc = "Go to previous diagnostic"
					keymap.set("n", "[d", function()
						vim.diagnostic.jump({ count = -1 })
					end, opts) -- jump to previous diagnostic in buffer

					opts.desc = "Go to next diagnostic"
					keymap.set("n", "]d", function()
						vim.diagnostic.jump({ count = 1 })
					end, opts) -- jump to next diagnostic in buffer

					opts.desc = "Show documentation for what is under cursor"
					keymap.set("n", "K", vim.lsp.buf.hover, opts) -- show documentation for what is under cursor

					opts.desc = "Restart LSP"
					keymap.set("n", "<leader>rs", "<cmd>lsp restart<CR>", opts) -- mapping to restart lsp if necessary
				end,
			})

			vim.diagnostic.config({
				-- [d / ]d open the jumped-to diagnostic in a float
				jump = {
					on_jump = function(diagnostic, bufnr)
						if diagnostic then
							vim.diagnostic.open_float({ bufnr = bufnr, scope = "cursor", focus = false })
						end
					end,
				},
				signs = {
					text = {
						[vim.diagnostic.severity.ERROR] = " ",
						[vim.diagnostic.severity.WARN] = " ",
						[vim.diagnostic.severity.HINT] = "󰠠 ",
						[vim.diagnostic.severity.INFO] = " ",
					},
				},
			})

			-- used to enable autocompletion (assign to every language server)
			vim.lsp.config("*", {
				capabilities = require("blink.cmp").get_lsp_capabilities(),
			})

			local names = vim.tbl_keys(languages.servers)
			table.sort(names)
			for _, name in ipairs(names) do
				if next(languages.servers[name]) then
					vim.lsp.config(name, languages.servers[name])
				end
			end

			require("distky.lsp.idle").setup()
			vim.lsp.enable(names)
		end,
	},
	{
		-- Neovim API types for lua_ls (replaces neodev.nvim)
		"folke/lazydev.nvim",
		ft = "lua",
		opts = {
			library = {
				{ path = "${3rd}/luv/library", words = { "vim%.uv" } },
			},
		},
	},
}
