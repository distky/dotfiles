-- Notes: markdown-oxide, the PKM language server (wikilinks, backlinks, daily
-- notes, tags), and harper-ls for grammar and spelling. Both attach only inside
-- the vault (lua/distky/notes/init.lua), so markdown in code projects stays
-- untouched. No formatter here: the web pack owns markdown formatting.
local function vault_root(bufnr, on_dir)
	local notes = require("distky.notes")
	if notes.in_vault(vim.api.nvim_buf_get_name(bufnr)) then
		on_dir(notes.vault)
	end
end

return {
	servers = {
		markdown_oxide = {
			root_dir = vault_root,
			handlers = {
				["textDocument/rename"] = function(...)
					return require("distky.notes").on_rename(...)
				end,
			},
		},
		harper_ls = {
			root_dir = vault_root,
			filetypes = { "markdown" },
			settings = {
				["harper-ls"] = {
					-- don't spell-check the text inside [links](...)
					markdown = { IgnoreLinkTitle = true },
				},
			},
		},
	},
}
