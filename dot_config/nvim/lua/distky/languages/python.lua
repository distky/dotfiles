-- Python: pyrefly for types, ruff for lint and formatting.
return {
	servers = {
		pyrefly = {},
		ruff = {},
	},
	formatters = {
		python = { "ruff_organize_imports", "ruff_format" },
	},
	parsers = { "python" },
}
