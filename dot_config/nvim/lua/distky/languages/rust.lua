-- Rust. rust-analyzer and rustfmt come from rustup so they match the toolchain:
--   rustup component add rust-analyzer rustfmt clippy
return {
	servers = {
		rust_analyzer = {
			install = "system",
			settings = {
				["rust-analyzer"] = {
					check = { command = "clippy" },
				},
			},
		},
	},
	formatters = {
		rust = { "rustfmt" },
	},
	parsers = { "rust" },
}
