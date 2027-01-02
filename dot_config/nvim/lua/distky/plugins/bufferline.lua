return {
	"akinsho/bufferline.nvim",
	version = "*",
	-- loading it on the dashboard would bring back the tabline that the dashboard hides
	event = { "BufReadPre", "BufNewFile", "TabNew", "User SnacksDashboardClosed" },
	opts = {
		options = {
			mode = "tabs",
		},
	},
}
