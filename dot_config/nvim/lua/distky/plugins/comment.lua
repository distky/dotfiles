return {
	"numToStr/Comment.nvim",
	event = { "BufReadPre", "BufNewFile" },
	dependencies = {
		"JoosepAlviste/nvim-ts-context-commentstring",
	},
	config = function()
		-- import comment plugin safely
		local comment = require("Comment")

		local ts_context_commentstring = require("ts_context_commentstring.integrations.comment_nvim")
		local ts_pre_hook = ts_context_commentstring.create_pre_hook()

		-- enable comment
		---@diagnostic disable-next-line: missing-fields -- Comment.nvim's config type marks every field required, but all have defaults
		comment.setup({
			-- for commenting tsx, jsx, svelte, html files
			pre_hook = function(ctx)
				local cstr = ts_pre_hook(ctx)
				if cstr then
					return cstr
				end
				-- Filetypes with no treesitter parser (e.g. .env -> "env"): on Neovim
				-- 0.11+ get_parser() returns nil, which crashes Comment.nvim's own
				-- treesitter lookup. Resolve the commentstring here instead.
				if not vim.treesitter.get_parser(0, nil, { error = false }) then
					-- get() is typed string|string[], but with a ctype it returns a string
					local ft_cstr = require("Comment.ft").get(vim.bo.filetype, ctx.ctype)
					if type(ft_cstr) == "string" then
						return ft_cstr
					end
				end
				return vim.bo.commentstring
			end,
		})
	end,
}
