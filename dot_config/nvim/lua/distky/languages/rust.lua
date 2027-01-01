-- Rust. rust-analyzer and rustfmt come from rustup so they match the toolchain:
--   rustup component add rust-analyzer rustfmt clippy
return {
	servers = {
		rust_analyzer = {
			install = "system",
			settings = {
				["rust-analyzer"] = {
					check = { command = "clippy" },
					cargo = { allFeatures = true },
					files = {
						exclude = {
							".direnv",
							".git",
							".jj",
							".github",
							".gitlab",
							"bin",
							"node_modules",
							"target",
							"venv",
							".venv",
						},
					},
				},
			},
		},
	},
	formatters = {
		rust = { "rustfmt" },
	},
	parsers = { "rust" },
}
