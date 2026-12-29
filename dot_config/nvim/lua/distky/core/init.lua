require("distky.core.options")
require("distky.core.keymaps")
vim.cmd.colorscheme("palette") -- colors/palette.lua
require("distky.palette_reload").setup()
require("distky.container").setup()
require("distky.live_sessions").setup()
