-- <C-/> goes to the shell from anywhere, and hides the terminal it is pressed in.
-- Many terminals, and tmux, send it as <C-_>.
local function focus()
	require("distky.ui.terminal").focus()
end

return {
	"folke/snacks.nvim",
	opts = {
		terminal = {
			win = {
				keys = {
					hide_slash = { "<C-/>", "hide", mode = { "n", "t" }, desc = "Hide the terminal" },
					hide_underscore = { "<C-_>", "hide", mode = { "n", "t" }, desc = "which_key_ignore" },
				},
			},
		},
	},
	keys = {
		{ "<C-/>", focus, mode = { "n", "t" }, desc = "Terminal" },
		{ "<C-_>", focus, mode = { "n", "t" }, desc = "which_key_ignore" },
	},
}
