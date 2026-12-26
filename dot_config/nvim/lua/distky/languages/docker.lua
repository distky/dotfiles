-- Dockerfiles: dockerls for completion, hover, diagnostics and formatting (no
-- formatter here, so the formatting owner falls back to the server).
return {
	servers = {
		dockerls = {},
	},
	parsers = { "dockerfile" },
}
