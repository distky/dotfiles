return {
	"stevearc/conform.nvim",
	event = { "BufReadPre", "BufNewFile" },
	config = function()
		local conform = require("conform")
		local languages = require("distky.languages")

		conform.setup({
			-- declared per language in lua/distky/languages/
			formatters_by_ft = languages.formatters_by_ft,
			formatters = languages.formatter_defs,
			format_on_save = function(bufnr)
				if require("distky.scratch").owns(vim.api.nvim_buf_get_name(bufnr)) then
					return -- saved by hiding it, and named in a way no formatter knows
				end
				return { lsp_format = "fallback", async = false, timeout_ms = 1000 }
			end,
		})

		vim.keymap.set({ "n", "v" }, "<leader>mp", function()
			conform.format({
				lsp_format = "fallback",
				async = false,
				timeout_ms = 2000,
			})
		end, { desc = "Format file or range (in visual mode)" })
	end,
}
