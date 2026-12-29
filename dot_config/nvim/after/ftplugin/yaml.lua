local bufnr = vim.api.nvim_get_current_buf()
if require("distky.languages.java.spring").is_properties(bufnr) then
	require("distky.languages.java.placeholders").watch(bufnr)
end
