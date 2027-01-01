-- Python: pyrefly for types, ruff for lint and formatting.
return {
	servers = {
		pyrefly = {
			settings = {
				python = {
					analysis = {
						-- shown with <leader>uh; argument names are off by default
						inlayHints = { callArgumentNames = "partial", functionReturnTypes = true, variableTypes = true },
					},
				},
			},
		},
		ruff = {
			cmd_env = { RUFF_TRACE = "messages" },
			init_options = { settings = { logLevel = "error" } },
			-- pyrefly's hover, not ruff's
			on_attach = function(client)
				client.server_capabilities.hoverProvider = false
			end,
		},
	},
	formatters = {
		python = { "ruff_organize_imports", "ruff_format" },
	},
	parsers = { "python" },
	runners = { python = { "python3", "-u", "-" } },
}
