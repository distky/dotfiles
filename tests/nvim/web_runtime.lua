-- Which runtime a package.json script runs on (lua/distky/languages/web/runtime.lua).
-- Run from the repo root:  nvim --headless -l tests/nvim/web_runtime.lua
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
-- The runtimepath loader runs before package.path, so put the source tree first
-- or require() finds the deployed ~/.config/nvim copy instead.
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. package.path
local runtime = require("distky.languages.web.runtime")

local tmp = vim.uv.fs_realpath(vim.fn.fnamemodify(vim.fn.tempname(), ":h")) .. "/web_runtime"
local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end
local function write(rel, text)
	local path = tmp .. "/" .. rel
	vim.fn.mkdir(vim.fs.dirname(path), "p")
	vim.fn.writefile(vim.split(text, "\n"), path)
end

write("repo/bun.lock", "")
write("repo/node_modules/.bin/vite", "#!/usr/bin/env node\nx")
write("repo/node_modules/.bin/buntool", "#!/usr/bin/env bun\nx")
write("repo/node_modules/.bin/shim", '#!/bin/sh\nexec node "$basedir/x.js" "$@"')

local cases = {
	{ "vite dev", "node" },
	{ "bun vite dev", "node" },
	{ "bun run vite dev", "node" },
	{ "bunx vite", "node" },
	{ "bun --bun vite dev", "bun" },
	{ "bun run --bun vite dev", "bun" },
	{ "bun --watch src/index.ts", "bun" },
	{ "NODE_ENV=production bun src/index.ts", "bun" },
	{ "bun test", "bun" },
	{ "bun vite build && bun --bun vite preview", "bun" },
	{ "bun --bun vite build && vite preview", "node" },
	{ "node server.js", "node" },
	{ "buntool", "bun" },
	{ "shim", "node" },
	{ "bun run again", "node" },
	{ "bun run loop", nil },
	{ "bun run --filter web dev", nil },
	{ "cargo test", nil },
}
for _, case in ipairs(cases) do
	write(
		"repo/app/package.json",
		vim.json.encode({ scripts = { it = case[1], again = "vite dev", loop = "bun run loop" } })
	)
	local found
	for _, script in ipairs(runtime.scripts(tmp .. "/repo/app")) do
		found = script.name == "it" and script.runtime or found
	end
	check(case[1], found, case[2])
end

write("repo/forced/bunfig.toml", "[test]\nbun = false\n[run]\nbun = true")
write(
	"repo/forced/package.json",
	vim.json.encode({ scripts = { start = "vite", dev = "node a.js", build = "vite build" } })
)
local forced = runtime.scripts(tmp .. "/repo/forced")
check(
	"bunfig [run] bun = true",
	vim.tbl_map(function(s)
		return s.runtime
	end, forced),
	{ "bun", "bun", "bun" }
)
check(
	"dev and start come first",
	vim.tbl_map(function(s)
		return s.name
	end, forced),
	{ "dev", "start", "build" }
)
check("no package.json", runtime.scripts(tmp .. "/none"), {})
check("runner from the lockfile above", runtime.runner(tmp .. "/repo/app"), "bun")

check("exec", runtime.exec("bun --watch a.ts"), "exec bun --watch a.ts")
check("exec keeps env", runtime.exec("A=1 B=2 bun a.ts"), "A=1 B=2 exec bun a.ts")
check("exec: only the last command", runtime.exec("bun a.ts && bun b.ts"), "bun a.ts && exec bun b.ts")
check("exec: not a bun command", runtime.exec("vite dev"), nil)

vim.fn.delete(tmp, "rf")
print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
