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
			-- dashboard: plugins/dashboard.lua
			-- images in buffers and markdown; tmux needs allow-passthrough (dot_tmux.conf)
			-- local ones only: see ui/images.lua
			image = {
				enabled = true,
				resolve = function(...)
					return require("distky.ui.images").resolve(...)
				end,
			},
			indent = { enabled = true, indent = { char = "┊" } },
			-- its colors come from ~/.config/lazygit/config.yml, which wins over snacks' theme
			lazygit = { enabled = true },
			-- vim.ui.input, at the cursor and wide enough for the longest prompt (notes/init.lua)
			input = { enabled = true, win = { relative = "cursor", row = -3, col = 0, width = 76 } },
			-- for vim.ui.select; files and text are found with telescope
			picker = { enabled = true },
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
					-- off at first, and for every file: snacks' own toggle is for one.
					-- What a server shows is set in its language pack.
					Snacks.toggle
						.new({
							id = "inlay_hints_everywhere",
							name = "Inlay Hints",
							get = function()
								return vim.lsp.inlay_hint.is_enabled()
							end,
							set = function(state)
								vim.lsp.inlay_hint.enable(state)
							end,
						})
						:map("<leader>uh")
					-- focus: fade all but the block at the cursor, show one window centered
					-- (and faded), or show it at full size
					Snacks.toggle.dim():map("<leader>uD")
					for key, toggle in pairs({ ["<leader>uz"] = Snacks.toggle.zen(), ["<leader>uZ"] = Snacks.toggle.zoom(), ["<leader>sm"] = Snacks.toggle.zoom() }) do
						toggle.opts.notify = false -- you can see it
						toggle:map(key)
					end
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
	performance = {
		-- Neovim's own plugins that aren't used
		rtp = { disabled_plugins = { "tohtml", "tutor", "rplugin" } },
	},
	-- no plugin needs luarocks; re-enable if one ever does
	rocks = {
		enabled = false,
	},
})
