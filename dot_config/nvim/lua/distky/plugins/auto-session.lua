return {
	"rmagatti/auto-session",
	config = function()
		local auto_session = require("auto-session")

		auto_session.setup({
			auto_restore_enabled = false,
			auto_session_suppress_dirs = { "~/", "~/Dev/", "~/Downloads", "~/Documents", "~/Desktop/" },
			cwd_change_handling = true,
			lazy_support = false, -- only for restoring at startup; its check loads lazy.nvim's window
			-- registering :Telescope session-lens would load telescope at startup;
			-- <leader>wf doesn't need it
			session_lens = { load_on_setup = false },
		})

		local keymap = vim.keymap

		-- Loading a session closes every buffer, unsaved ones and terminals too.
		local function load_with(command)
			return function()
				local unsaved = require("distky.unsaved")
				unsaved.ask("This Neovim", unsaved.work(), "load a session", function(answer)
					if answer == "save" then
						local ok, err = unsaved.save_all()
						if not ok then
							return vim.notify("No session loaded: " .. err, vim.log.levels.ERROR)
						end
					end
					vim.cmd(command)
				end)
			end
		end

		keymap.set("n", "<leader>wr", load_with("SessionRestore"), { desc = "Restore session for cwd" }) -- restore last workspace session for current directory
		-- every folder with a saved session; <C-d> in the list deletes one
		keymap.set("n", "<leader>wf", load_with("AutoSession search"), { desc = "Find a saved session and open it" })
		keymap.set("n", "<leader>ws", "<cmd>SessionSave<CR>", { desc = "Save session for auto session root dir" }) -- save workspace session for current working directory
	end,
}
