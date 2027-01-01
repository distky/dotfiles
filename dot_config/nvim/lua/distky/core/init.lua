require("distky.core.options")
require("distky.core.keymaps")
require("distky.core.autocmds")
vim.cmd.colorscheme("palette") -- colors/palette.lua
require("distky.live_sessions").setup()

-- Not needed for the first screen: these wait for the first file, whose filetype
-- may start a container, or for lazy.nvim's VeryLazy just after the screen is drawn.
local group = vim.api.nvim_create_augroup("distky_late", { clear = true })
local function late()
	vim.api.nvim_del_augroup_by_id(group)
	require("distky.palette_reload").setup()
	require("distky.container").setup()
end
vim.api.nvim_create_autocmd({ "BufReadPre", "BufNewFile", "StdinReadPre" }, { group = group, callback = late })
vim.api.nvim_create_autocmd("User", { group = group, pattern = "VeryLazy", callback = late })
