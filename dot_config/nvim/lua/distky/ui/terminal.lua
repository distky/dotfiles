-- Keys shared by the terminals: the host's shell (<C-/>, plugins/terminal.lua) and
-- the container's (container/terminal.lua).
local M = {}

-- snacks' own double <Esc> passes the first one on, and a shell then takes the next
-- letter for Alt with that letter. As one mapping, the pair never reaches it.
M.LEAVE = {
	"<Esc><Esc>",
	function()
		return "<C-\\><C-n>" -- stopinsert would wait for another key
	end,
	mode = "t",
	expr = true,
	desc = "Double escape to normal mode",
}

-- Go to this folder's shell, opening it if needed. A count picks another: 2<C-/>.
function M.focus()
	Snacks.terminal.focus(nil, { win = { keys = { term_normal = M.LEAVE } } })
end

-- <C-h/j/k/l> while typing in a terminal. vim-tmux-navigator's own mappings for this
-- are written for Vim: in Neovim they type the command into the shell. A floating
-- terminal (lazygit) gets the key itself.
function M.map_navigation()
	for key, direction in pairs({ h = "Left", j = "Down", k = "Up", l = "Right" }) do
		local lhs = "<C-" .. key .. ">"
		vim.keymap.set("t", lhs, function()
			if vim.api.nvim_win_get_config(0).relative ~= "" then
				return lhs
			end
			return "<Cmd>TmuxNavigate" .. direction .. "<CR>"
		end, { expr = true, desc = "Go to the window: " .. direction:lower() })
	end
end

return M
