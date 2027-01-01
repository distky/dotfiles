-- The welcome screen, drawn by snacks.nvim (its other parts: lua/distky/lazy.lua).
-- An action that isn't a command presses those keys, so the real mapping runs.
return {
	"folke/snacks.nvim",
	opts = {
		-- no "~" below the last line
		styles = { dashboard = { wo = { fillchars = "eob: " } } },
		dashboard = {
			enabled = true,
			preset = {
				keys = {
					{ icon = "󰱼 ", key = "f", desc = "Find File", action = "<leader>ff" },
					{ icon = " ", key = "g", desc = "Find Text", action = "<leader>fs" },
					{ icon = " ", key = "r", desc = "Recent Files", action = "<leader>fr" },
					{ icon = " ", key = "n", desc = "New File", action = ":enew" },
					{ icon = " ", key = "e", desc = "File Explorer", action = "<leader>ee" },
					{ icon = "󰁯 ", key = "s", desc = "Restore This Folder's Session", action = "<leader>wr" },
					{ icon = " ", key = "S", desc = "Saved Sessions", action = "<leader>wf" },
					{ icon = "󰆍 ", key = "l", desc = "Live Sessions", action = "<leader>wl" },
					{ icon = "󰃭 ", key = "t", desc = "Today's Note", action = "<leader>zt" },
					{
						icon = " ",
						key = "c",
						desc = "Config",
						action = function()
							require("telescope.builtin").find_files({ cwd = vim.fn.stdpath("config") })
						end,
					},
					{ icon = " ", key = "q", desc = "Quit", action = ":qa" },
				},
			},
			sections = {
				{ section = "header" },
				{ section = "keys", padding = 1 },
				{
					icon = " ",
					title = "Recent Projects",
					indent = 2,
					padding = 1,
					-- Nested, because snacks gives a titled section's action to its title.
					-- Its own action would restore the folder's session without asking about
					-- unsaved files (auto-session.lua).
					{
						section = "projects",
						action = function(dir)
							vim.fn.chdir(dir)
							require("telescope.builtin").find_files()
						end,
					},
				},
				{ section = "startup" },
			},
		},
	},
}
