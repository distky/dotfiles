return {
	"nvim-lualine/lualine.nvim",
	dependencies = { "nvim-tree/nvim-web-devicons" },
	config = function()
		local lualine = require("lualine")
		local lazy_status = require("lazy.status") -- to configure lazy pending updates count

		-- Built from the palette for the current 'background', so the
		-- statusline follows the appearance with the colorscheme.
		local function theme()
			local p = require("distky.palette")[vim.o.background]
			local function mode(color)
				return {
					a = { bg = color, fg = p.bg, gui = "bold" },
					b = { bg = p.bg, fg = p.fg },
					c = { bg = p.bg, fg = p.fg },
				}
			end
			return {
				normal = mode(p.ink.accent),
				insert = mode(p.green),
				visual = mode(p.ink.keyword),
				command = mode(p.ink.command),
				replace = mode(p.red),
				terminal = mode(p.ink.terminal),
				inactive = {
					a = { bg = p.selection, fg = p.comment, gui = "bold" },
					b = { bg = p.selection, fg = p.comment },
					c = { bg = p.selection, fg = p.comment },
				},
			}
		end

		-- configure lualine with modified theme
		local opts = {
			options = {
				theme = theme(),
			},
			sections = {
				lualine_x = {
					{
						-- while <leader>sm would restore the sizes: vim-maximizer compares the
						-- same way, so resizing by hand ends it
						function()
							return "󰊓 MAXIMIZED"
						end,
						cond = function()
							local sizes = vim.t.maximizer_sizes
							return sizes ~= nil and sizes.after == vim.fn.winrestcmd()
						end,
						color = function()
							return { fg = require("distky.palette")[vim.o.background].orange, gui = "bold" }
						end,
					},
					{
						function()
							return require("distky.debug_sessions").status()
						end,
						color = function()
							return { fg = require("distky.palette")[vim.o.background].yellow }
						end,
					},
					{
						lazy_status.updates,
						cond = lazy_status.has_updates,
						color = function()
							return { fg = require("distky.palette")[vim.o.background].orange }
						end,
					},
					{ "encoding" },
					{ "fileformat" },
					{ "filetype" },
				},
				lualine_c = {
					{
						"filename",
						file_status = true, -- Displays file status (readonly status, modified status)
						newfile_status = false, -- Display new file status (new file means no write after created)
						path = 3, -- 0: Just the filename
						-- 1: Relative path
						-- 2: Absolute path
						-- 3: Absolute path, with tilde as the home directory
						-- 4: Filename and parent dir, with tilde as the home directory

						shorting_target = 40, -- Shortens path to leave 40 spaces in the window
						-- for other components. (terrible name, any suggestions?)
						symbols = {
							modified = "[+]", -- Text to show when the file is modified.
							readonly = "[-]", -- Text to show when the file is non-modifiable or readonly.
							unnamed = "[No Name]", -- Text to show for unnamed buffers.
							newfile = "[New]", -- Text to show for newly created file before first write
						},
					},
				},
			},
		}
		lualine.setup(opts)

		vim.api.nvim_create_autocmd("WinResized", {
			group = vim.api.nvim_create_augroup("distky_lualine_maximized", { clear = true }),
			desc = "Show or hide the maximized marker at once, not at the next refresh",
			callback = function()
				lualine.refresh()
			end,
		})

		vim.api.nvim_create_autocmd("ColorScheme", {
			group = vim.api.nvim_create_augroup("distky_lualine_theme", { clear = true }),
			desc = "Rebuild the lualine theme for the new 'background'",
			callback = function()
				opts.options.theme = theme()
				lualine.setup(opts)
			end,
		})
	end,
}
