-- Project toolchain resolution (lua/distky/languages/web/toolchain.lua).
-- Run from the repo root:  nvim --headless -l tests/nvim/web_toolchain.lua
-- Builds throwaway projects in a temp dir and checks what resolve() returns.
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
-- The runtimepath loader runs before package.path, so put the source tree first
-- or require() finds the deployed ~/.config/nvim copy instead.
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. repo .. "/dot_config/nvim/lua/?/init.lua;" .. package.path

local toolchain = require("distky.languages.web.toolchain")

-- Resolve symlinks (macOS /var -> /private/var) the way buffer names are.
local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")
tmp = assert(vim.uv.fs_realpath(tmp))
local failures, passed = 0, 0

local function write(rel, content)
	local path = tmp .. "/" .. rel
	vim.fn.mkdir(vim.fs.dirname(path), "p")
	if type(content) == "table" then
		content = vim.json.encode(content)
	end
	vim.fn.writefile(vim.split(content or "", "\n"), path)
	return path
end

-- A project root: a .git dir so the upward search stops there.
local function project(name, files)
	vim.fn.mkdir(tmp .. "/" .. name .. "/.git", "p")
	for rel, content in pairs(files or {}) do
		write(name .. "/" .. rel, content)
	end
end

local function buf(rel)
	return vim.fn.bufadd(write(rel, "// source"))
end

local function linters(set)
	local names = vim.tbl_keys(set)
	table.sort(names)
	return table.concat(names, "+")
end

local function check(name, rel, want_linters, want_formatter, want_root)
	local got = toolchain.resolve(buf(rel))
	local ok = linters(got.linters) == want_linters and got.formatter == want_formatter
	if want_root then
		ok = ok and got.root == vim.fs.normalize(tmp .. "/" .. want_root)
	end
	if ok then
		passed = passed + 1
		print("ok    " .. name)
	else
		failures = failures + 1
		print(
			string.format(
				"FAIL  %s\n      want %s / %s%s\n      got  %s / %s (root %s)\n      evidence %s",
				name,
				want_linters,
				want_formatter,
				want_root and (" (root " .. want_root .. ")") or "",
				linters(got.linters),
				got.formatter,
				got.root,
				vim.inspect(got.evidence)
			)
		)
	end
end

-- oxc project with leftovers from an old ESLint/Prettier setup: scripts win.
project("oxc-leftovers", {
	["package.json"] = {
		scripts = { lint = "oxlint", format = "oxfmt" },
		devDependencies = { oxlint = "1", oxfmt = "1" },
	},
	[".eslintrc.json"] = "{}",
	[".prettierrc"] = "{}",
})
check("scripts beat leftover config files", "oxc-leftovers/src/a.ts", "oxlint", "oxfmt", "oxc-leftovers")

project("eslint-prettier", {
	["package.json"] = {
		scripts = { lint = "eslint .", format = "prettier --write ." },
		devDependencies = { eslint = "9", prettier = "3" },
	},
	["eslint.config.js"] = "export default []",
})
check("eslint + prettier project", "eslint-prettier/src/a.ts", "eslint", "prettier", "eslint-prettier")

project("migration", {
	["package.json"] = {
		scripts = { lint = "oxlint && eslint .", format = "prettier --write .", check = "oxfmt --check" },
	},
})
check("both linters run; formatter from the format script", "migration/a.ts", "eslint+oxlint", "prettier")

project("fmt-script", {
	["package.json"] = {
		scripts = { fmt = "oxfmt", check = "prettier --check ." },
	},
})
check("formatter in a fmt-named script wins", "fmt-script/a.ts", "oxlint", "oxfmt")

project("formatter-tie", {
	["package.json"] = {
		scripts = { ci = "prettier --check . && oxfmt --check" },
	},
})
check("formatter tie falls back to prettier", "formatter-tie/a.ts", "oxlint", "prettier")

project("deps-only", {
	["package.json"] = { devDependencies = { eslint = "9", prettier = "3" } },
})
check("dependencies when no script mentions a tool", "deps-only/a.ts", "eslint", "prettier")

project("deps-tie", {
	["package.json"] = { devDependencies = { oxfmt = "1", prettier = "3" } },
})
check("dependency formatter tie falls back to prettier", "deps-tie/a.ts", "oxlint", "prettier")

project("word-boundary", {
	["package.json"] = {
		scripts = { lint = "oxlint", postinstall = "node scripts/eslint-plugin-foo.js --prettier-ish" },
		devDependencies = { ["eslint-plugin-foo"] = "1", ["prettier-plugin-svelte"] = "3" },
	},
})
check("tool names only match as whole commands", "word-boundary/a.ts", "oxlint", "oxfmt")

project("local-bin", {
	["package.json"] = { scripts = { lint = "node_modules/.bin/eslint src", format = "npx prettier -w ." } },
})
check("paths and runners before the command still match", "local-bin/a.ts", "eslint", "prettier")

project("lint-staged", {
	["package.json"] = {
		scripts = { lint = "oxlint" },
		["lint-staged"] = { ["*.{ts,svelte}"] = { "prettier --write" } },
	},
})
check("lint-staged counts as a script", "lint-staged/a.ts", "oxlint", "prettier")

-- Monorepo: each axis comes from the nearest package.json that declares it.
project("mono", {
	["package.json"] = { scripts = { format = "prettier --write ." }, devDependencies = { prettier = "3" } },
	["apps/web/package.json"] = { scripts = { lint = "eslint ." } },
	["packages/new/package.json"] = { scripts = { lint = "oxlint" } },
	["packages/plain/package.json"] = { name = "plain" },
})
check("monorepo: nested eslint, formatter from root", "mono/apps/web/src/a.ts", "eslint", "prettier", "mono/apps/web")
check(
	"monorepo: nested oxlint, formatter from root",
	"mono/packages/new/a.ts",
	"oxlint",
	"prettier",
	"mono/packages/new"
)
check("monorepo: undeclared package inherits root", "mono/packages/plain/a.ts", "oxlint", "prettier")

-- No package.json anywhere: config files are the only signal.
project("no-pkg-prettier", { [".prettierrc"] = "{}", ["eslint.config.js"] = "" })
check("no package.json: config files decide", "no-pkg-prettier/docs/a.md", "eslint", "prettier")

project("bare")
check("nothing declared: oxc default", "bare/a.ts", "oxlint", "oxfmt", "bare")

-- A package.json that declares nothing: config files are not consulted.
project("pkg-silent", { ["package.json"] = { name = "x" }, [".prettierrc"] = "{}" })
check("package.json present but silent: oxc default", "pkg-silent/a.ts", "oxlint", "oxfmt")

-- Cache: a stale answer survives until forget() is called for the project.
project("cache", { ["package.json"] = { scripts = { format = "oxfmt" } } })
check("cache: first resolve", "cache/a.ts", "oxlint", "oxfmt")
write("cache/package.json", vim.json.encode({ scripts = { format = "prettier -w ." } }))
check("cache: still cached before forget", "cache/a.ts", "oxlint", "oxfmt")
toolchain.forget(tmp .. "/cache")
check("cache: re-resolved after forget", "cache/a.ts", "oxlint", "prettier")

-- Bun's formatter: `bun fmt` in a script, or a [fmt] section in bunfig.toml.
project("bun-script", {
	["package.json"] = { scripts = { lint = "oxlint", fmt = "bun fmt" } },
	["bun.lock"] = "",
})
check("bun fmt script declares bun", "bun-script/a.ts", "oxlint", "bun")

project("bun-script-flags", {
	["package.json"] = { scripts = { check = "bun fmt --check && oxlint" } },
})
check("bun fmt matches with flags after it", "bun-script-flags/a.ts", "oxlint", "bun")

project("bun-run", {
	["package.json"] = { scripts = { dev = "bun run fmt", build = "bun build ./src" } },
	["bun.lock"] = "",
})
check("bun as package manager / runner is not bun fmt", "bun-run/a.ts", "oxlint", "oxfmt")

project("bunfig", {
	["package.json"] = { name = "x" },
	["bunfig.toml"] = "[install]\nexact = true\n\n[fmt]\nsemi = false",
})
check("bunfig.toml [fmt] declares bun", "bunfig/src/a.ts", "oxlint", "bun")

project("bunfig-no-fmt", {
	["package.json"] = { name = "x" },
	["bunfig.toml"] = "[install]\nexact = true",
})
check("bunfig.toml without [fmt] declares nothing", "bunfig-no-fmt/a.ts", "oxlint", "oxfmt")

project("bun-prettier-tie", {
	["package.json"] = { devDependencies = { prettier = "3" } },
	["bunfig.toml"] = "[fmt]",
})
check("bunfig [fmt] vs prettier dependency ties to prettier", "bun-prettier-tie/a.ts", "oxlint", "prettier")

project("bun-script-beats-deps", {
	["package.json"] = { scripts = { format = "bun fmt" }, devDependencies = { prettier = "3" } },
})
check("bun fmt script beats a leftover prettier dependency", "bun-script-beats-deps/a.ts", "oxlint", "bun")

-- Per-filetype formatter: oxfmt, bun and prettier all format svelte.
local function check_ft(name, rel, ft, want)
	local b = buf(rel)
	vim.bo[b].filetype = ft
	local got, why = toolchain.formatter_for(b)
	if got == want then
		passed = passed + 1
		print("ok    " .. name)
	else
		failures = failures + 1
		print(string.format("FAIL  %s\n      want %s\n      got  %s (%s)", name, want, got, why))
	end
end

check_ft("oxfmt project: svelte uses oxfmt", "bare/App.svelte", "svelte", "oxfmt")
check_ft("oxfmt project: typescript stays oxfmt", "bare/b.ts", "typescript", "oxfmt")
check_ft("bun project: svelte uses bun", "bun-script/App.svelte", "svelte", "bun")
check_ft("prettier project: svelte uses prettier", "eslint-prettier/src/App.svelte", "svelte", "prettier")

vim.fn.delete(tmp, "rf")
print(string.format("\n%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
