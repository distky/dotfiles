return {
	-- Java extras over the native client: library sources (jdt:// buffers) and
	-- jdtls's code actions. The server itself comes from the java language pack.
	"mfussenegger/nvim-jdtls",
	lazy = false, -- its lsp/jdtls.lua must be on the runtimepath before servers are enabled
}
