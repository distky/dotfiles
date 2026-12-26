local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not vim.uv.fs_stat(lazypath) then
	vim.fn.system({
		"git",
		"clone",
		"--filter=blob:none",
		"https://github.com/folke/lazy.nvim.git",
		"--branch=stable", -- latest stable release
		lazypath,
	})
end
vim.opt.rtp:prepend(lazypath)

require("lazy").setup({
	{ import = "distky.plugins" },
	{ import = "distky.plugins.lsp" },
	{ "echasnovski/mini.nvim", version = "*" },
	{
		"folke/snacks.nvim",
		priority = 1000,
		lazy = false,
		---@type snacks.Config
		opts = {
			-- your configuration comes here
			-- or leave it empty to use the default settings
			-- refer to the configuration section below
			bigfile = { enabled = true },
			-- dashboard = { enabled = true },
			-- images in buffers and markdown; tmux needs allow-passthrough (dot_tmux.conf)
			-- local ones only: see images.lua
			image = {
				enabled = true,
				resolve = function(...)
					return require("distky.images").resolve(...)
				end,
			},
			indent = { enabled = true, indent = { char = "┊" } },
			-- lazygit themed from the current colorscheme, follows light/dark
			lazygit = {
				enabled = true,
				-- the default groups are both plain text color, so the focused panel didn't stand out
				theme = {
					activeBorderColor = { fg = "Identifier", bold = true }, -- cyan
					inactiveBorderColor = { fg = "Comment" },
				},
			},
			-- dressing.nvim owns vim.ui.input / vim.ui.select (select via telescope)
			-- input = { enabled = true },
			notifier = { enabled = true },
			quickfile = { enabled = true },
			scroll = { enabled = true },
			-- statuscolumn = { enabled = true },
			words = { enabled = true },
		},
		init = function()
			-- toggles notify on change, and which-key shows whether each is on
			vim.api.nvim_create_autocmd("User", {
				pattern = "VeryLazy",
				callback = function()
					Snacks.toggle.option("wrap", { name = "Line Wrap" }):map("<leader>uw")
				end,
			})
		end,
		keys = {
			{
				"<leader>n",
				function()
					Snacks.notifier.show_history()
				end,
				desc = "Notification History",
			},
			{
				"<leader>un",
				function()
					Snacks.notifier.hide()
				end,
				desc = "Dismiss All Notifications",
			},
			{
				"<leader>lg",
				function()
					Snacks.lazygit()
				end,
				desc = "Lazygit",
			},
			{
				"<leader>lf",
				function()
					Snacks.lazygit.log_file()
				end,
				desc = "Lazygit current file history",
			},
			{
				"<leader>ll",
				function()
					Snacks.lazygit.log()
				end,
				desc = "Lazygit log",
			},
			{
				"<c-/>",
				function()
					Snacks.terminal()
				end,
				desc = "Toggle Terminal",
			},
			{
				"]]",
				function()
					Snacks.words.jump(vim.v.count1)
				end,
				desc = "Next Reference",
				mode = { "n" },
			},
			{
				"[[",
				function()
					Snacks.words.jump(-vim.v.count1)
				end,
				desc = "Prev Reference",
				mode = { "n" },
			},
		},
	},
}, {
	checker = {
		enabled = true,
		notify = false,
	},
	change_detection = {
		notify = false,
	},
	-- no "packspec": lazy.nvim crashes at startup on nvim-dap-view's newer pkg.json
	pkg = {
		sources = { "lazy", "rockspec" },
	},
	-- no plugin needs luarocks; re-enable if one ever does
	rocks = {
		enabled = false,
	},
})
