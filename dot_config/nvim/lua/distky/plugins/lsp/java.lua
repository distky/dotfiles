return {
	-- Java extras over the native client: library sources (jdt:// buffers) and
	-- jdtls's code actions. The server itself comes from the java language pack.
	"mfussenegger/nvim-jdtls",
	lazy = true, -- loads with nvim-lspconfig: its lsp/jdtls.lua must be found before servers are enabled
}
