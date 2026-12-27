-- The container's terminals, docked on one side: a shell for each workspace, which
-- keeps running while hidden, and the commands of :Container run. snacks.nvim opens
-- the window; in it, two quick <Esc> leave typing and q hides it. Neovim's keys for
-- moving a window (<C-w> with H, J, K, L or T for a tab) also bring it back from a
-- tab, which Neovim can't, and it reopens where it was put.
local SIDE = "right"
local SIZE = 0.4 -- of the editor's width, or its height at the top or bottom

-- snacks' own double <Esc> passes the first one on, and a shell then takes the next
-- letter for Alt with that letter. As one mapping, the pair never reaches it.
local LEAVE = {
	"<Esc><Esc>",
	function()
		return "<C-\\><C-n>" -- stopinsert would wait for another key
	end,
	mode = "t",
	expr = true,
	desc = "Double escape to normal mode",
}

local M = {}

local shells = {} -- workspace id -> its shell
local runs = {} -- workspace id and command -> its last run

local function running(terminal)
	return terminal ~= nil and terminal:buf_valid() and vim.fn.jobwait({ vim.bo[terminal.buf].channel }, 0)[1] == -1
end

-- Its window, in whichever tab. Not snacks' terminal.win: moving to a tab makes a
-- new window, which snacks doesn't know.
local function window(terminal)
	return vim.fn.win_findbuf(terminal.buf)[1]
end

local function hide(terminal)
	local win = window(terminal)
	if not win then
		return
	end
	local tab = vim.api.nvim_win_get_tabpage(win)
	if #vim.api.nvim_tabpage_list_wins(tab) == 1 then -- a tab of its own closes with it
		if #vim.api.nvim_list_tabpages() == 1 then
			vim.cmd("leftabove vnew") -- Neovim can't close its last window
		elseif tab == vim.api.nvim_get_current_tabpage() and vim.fn.tabpagenr("#") > 0 then
			vim.cmd("tabnext #") -- back to where you came from
		end
	end
	vim.api.nvim_win_close(win, true)
end

local function show(terminal)
	local win = window(terminal)
	if win then
		return vim.api.nvim_set_current_win(win)
	end
	local place = terminal.distky_place or SIDE
	terminal.opts.position = place == "tab" and SIDE or place
	terminal:show():focus() -- snacks starts typing on entering
	if place == "tab" then
		vim.cmd.wincmd("T")
	end
end

local function move(place)
	return function(terminal)
		terminal.distky_place = place
		hide(terminal)
		show(terminal)
	end
end

local function open(ws, title, command, opts)
	local terminal = Snacks.terminal.open(
		command,
		vim.tbl_extend("force", opts, {
			win = {
				position = SIDE,
				width = SIZE,
				height = SIZE,
				keys = {
					term_normal = LEAVE,
					q = { "q", hide, desc = "Hide the terminal" },
					{ "<C-w>H", move("left"), desc = "Move to the left" },
					{ "<C-w>J", move("bottom"), desc = "Move to the bottom" },
					{ "<C-w>K", move("top"), desc = "Move to the top" },
					{ "<C-w>L", move("right"), desc = "Move to the right" },
					{ "<C-w>T", move("tab"), desc = "Move to a tab" },
				},
				wo = { winbar = (" %s: %s"):format(ws.name, title):gsub("%%", "%%%%") },
			},
		})
	)
	-- container/init.lua keeps the container running for it, and finds the workspace
	vim.b[terminal.buf].distky_container = ws.id
	vim.b[terminal.buf].distky_container_root = ws.root
	return terminal
end

-- Replace a terminal whose command has ended, for example with its container.
local function clear(terminal)
	if terminal and terminal:buf_valid() then
		terminal:close()
	end
end

-- Show the workspace's shell and go there, or hide it when already in it. False
-- when there is none yet.
function M.toggle_shell(ws)
	local shell = shells[ws.id]
	if not running(shell) then
		return false
	elseif vim.api.nvim_get_current_buf() == shell.buf then
		hide(shell)
	else
		show(shell)
	end
	return true
end

function M.open_shell(ws, command)
	clear(shells[ws.id])
	shells[ws.id] = open(ws, "shell", command, {})
end

-- Stays open when the command ends, so its output can be read.
function M.run(ws, title, command)
	local key = ws.id .. "\n" .. title
	if not running(runs[key]) then
		clear(runs[key])
	end
	runs[key] = open(ws, title, command, { auto_close = false })
end

return M
