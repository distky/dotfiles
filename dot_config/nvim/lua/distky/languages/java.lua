-- Java and Spring Boot. jdtls runs in the workspace's Java container, so the
-- host needs no JDK. nvim-jdtls (plugins/lsp/java.lua) adds what plain LSP
-- lacks: opening library classes and jdtls's own refactorings. No formatter
-- here, so the formatting owner falls back to jdtls. Debugging: java/debug.lua.
-- Spring Boot: java/spring.lua, and its endpoint and bean pickers java/symbols.lua.
local debugger = require("distky.languages.java.debug")
local spring = require("distky.languages.java.spring")

-- jar files that jdtls loads as plugins
local bundles = vim.list_extend(vim.list_slice(debugger.bundles), spring.bundles)

return {
	servers = {
		jdtls = {
			install = "container",
			filetypes = { "java" },
			cmd = { "/opt/jdtls/start" },
			before_init = function(params, config)
				-- Loading nvim-jdtls installs the handler that runs jdtls_commands and its
				-- own. It otherwise loads with the first Java file, which may come later.
				pcall(require, "jdtls")
				-- Offline, it must not wait for downloads that can't happen.
				local ws = config and require("distky.container").workspace(config.root_dir)
				if ws then
					local offline = { offline = { enabled = ws.offline } }
					config.settings.java.import = { maven = offline, gradle = offline }
				end
				-- jdtls imports only the folders it also finds here
				params.initializationOptions = vim.tbl_extend("force", params.initializationOptions or {}, {
					bundles = bundles,
					workspaceFolders = vim.tbl_map(function(folder)
						return folder.uri
					end, params.workspaceFolders),
				})
			end,
			commands = spring.jdtls_commands,
			on_attach = require("distky.languages.java.symbols").set_keymaps,
			on_init = function(client)
				require("distky.languages.java.progress").on_init(client)
				require("distky.lsp_hover").correct(client, require("distky.languages.java.javadoc").label_examples)
			end,
			on_exit = vim.schedule_wrap(function(_, _, client_id)
				require("distky.languages.java.progress").on_exit(client_id)
			end),
			settings = {
				java = {
					-- follow pom.xml and build.gradle edits without asking
					configuration = { updateBuildConfiguration = "automatic" },
					eclipse = { downloadSources = true },
					saveActions = { organizeImports = true }, -- sort, add and drop imports on save
					maven = { downloadSources = true },
				},
			},
		},
		["spring-boot"] = spring.server,
	},
	debuggers = { java = debugger },
	parsers = { "java", "properties", "xml" },
}
