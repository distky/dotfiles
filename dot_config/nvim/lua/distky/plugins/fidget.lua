-- What language servers are busy with (indexing, checking), at the bottom right.
return {
	"j-hui/fidget.nvim",
	version = "*",
	event = "LspAttach",
	opts = {
		-- jdtls has its own notification: languages/java/progress.lua
		progress = { ignore = { "jdtls" } },
	},
}
