return {
	"rmagatti/auto-session",
	config = function()
		local auto_session = require("auto-session")

		auto_session.setup({
			auto_restore_enabled = false,
			auto_session_suppress_dirs = { "~/", "~/Dev/", "~/Downloads", "~/Documents", "~/Desktop/" },
			cwd_change_handling = true,
			-- registering :Telescope session-lens would load telescope at startup;
			-- <leader>wf doesn't need it
			session_lens = { load_on_setup = false },
		})

		local keymap = vim.keymap

		keymap.set("n", "<leader>wr", "<cmd>SessionRestore<CR>", { desc = "Restore session for cwd" }) -- restore last workspace session for current directory
		-- every folder with a saved session; <C-d> in the list deletes one
		keymap.set("n", "<leader>wf", "<cmd>AutoSession search<CR>", { desc = "Find a saved session and open it" })
		keymap.set("n", "<leader>ws", "<cmd>SessionSave<CR>", { desc = "Save session for auto session root dir" }) -- save workspace session for current working directory
	end,
}
