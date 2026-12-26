return {
	"williamboman/mason.nvim",
	dependencies = {
		"williamboman/mason-lspconfig.nvim",
		"WhoIsSethDaniel/mason-tool-installer.nvim",
	},
	-- Installing can wait until the first screen is drawn; the commands load it sooner.
	event = "VeryLazy",
	cmd = { "Mason", "MasonInstall", "MasonUpdate", "MasonLog", "MasonUninstall", "MasonUninstallAll",
		"MasonToolsInstall", "MasonToolsInstallSync", "MasonToolsUpdate", "MasonToolsUpdateSync", "MasonToolsClean" },
	-- Servers and formatters can't wait: `nvim file` starts them before mason loads,
	-- so its bin folder goes on PATH here.
	init = function()
		vim.env.PATH = vim.fs.joinpath(vim.fn.stdpath("data"), "mason/bin") .. ":" .. vim.env.PATH
	end,
	config = function()
		-- import mason
		local mason = require("mason")

		-- import mason-lspconfig
		local mason_lspconfig = require("mason-lspconfig")

		local mason_tool_installer = require("mason-tool-installer")

		-- enable mason and configure icons
		mason.setup({
			PATH = "skip", -- set in init
			ui = {
				icons = {
					package_installed = "✓",
					package_pending = "➜",
					package_uninstalled = "✗",
				},
			},
		})

		-- Mason only installs; which servers start is decided by the LSP layer.
		-- mason-lspconfig stays so tool-installer can map lspconfig names to packages.
		mason_lspconfig.setup({
			automatic_enable = false,
		})

		-- Servers and tools declared by the language packs, minus install = "system".
		mason_tool_installer.setup({
			ensure_installed = require("distky.languages").install,
		})
		-- its own check runs on VimEnter, which has usually passed by now
		if vim.v.vim_did_enter == 1 then
			mason_tool_installer.run_on_start()
		end
	end,
}
