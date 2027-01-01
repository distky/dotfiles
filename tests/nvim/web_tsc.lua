-- Which TypeScript a project's language server runs (lua/distky/languages/web/tsc.lua).
-- Run from the repo root:  nvim --headless -l tests/nvim/web_tsc.lua
-- The fake compilers record that they ran.
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
-- The runtimepath loader runs before package.path, so put the source tree first
-- or require() finds the deployed ~/.config/nvim copy instead.
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. package.path
local tsc = require("distky.languages.web.tsc")

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end

local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")
tmp = assert(vim.uv.fs_realpath(tmp))
local function write(path, lines)
	vim.fn.mkdir(vim.fs.dirname(path), "p")
	vim.fn.writefile(lines or {}, path)
	return path
end
-- A TypeScript in `dir`/node_modules; `script`: .bin holds a script, as with pnpm
local function typescript(dir, version, script)
	local code = { "#!/bin/sh", "echo ran >> " .. tmp .. "/ran", "echo Version " .. version }
	local modules = dir .. "/node_modules"
	write(modules .. "/typescript/package.json", { vim.json.encode({ name = "typescript", version = version }) })
	local real = write(modules .. "/typescript/bin/tsc", code)
	vim.uv.fs_chmod(real, 493) -- 755
	vim.fn.mkdir(modules .. "/.bin", "p")
	if script then
		vim.uv.fs_chmod(write(modules .. "/.bin/tsc", code), 493)
	else
		vim.uv.fs_symlink("../typescript/bin/tsc", modules .. "/.bin/tsc")
	end
	return modules .. "/.bin"
end
local function found(name)
	vim.fn.delete(tmp .. "/ran")
	local bin = tsc.find(tmp .. "/" .. name)
	return { bin and bin:gsub("^" .. vim.pesc(tmp) .. "/", "") or nil, vim.uv.fs_stat(tmp .. "/ran") ~= nil }
end

vim.env.PATH = typescript(tmp .. "/installed", "7.1.2") .. ":/usr/bin:/bin"
typescript(tmp .. "/new", "7.0.1")
check("a project's own TypeScript 7, without running it", found("new"), { "new/node_modules/.bin/tsc", false })
typescript(tmp .. "/old", "5.9.3")
check("the installed one where the project's is older", found("old"), { "tsc", false })
check("or has none", found("none"), { "tsc", false })
typescript(tmp .. "/pnpm", "7.0.1", true)
write(tmp .. "/pnpm/package.json", { '{ "name": "app", "version": "1.0.0" }' })
check("a script is asked, not taken for the project's version", found("pnpm"), { "pnpm/node_modules/.bin/tsc", true })

local function root(path)
	return tsc.root(vim.fn.bufadd(write(path)))
end
write(tmp .. "/mono/bun.lock")
check("a package starts at the lock file", root(tmp .. "/mono/packages/a/a.ts"), tmp .. "/mono")
write(tmp .. "/mono/packages/deno/deno.json")
check("Deno's files are left to Deno", root(tmp .. "/mono/packages/deno/a.ts"), nil)

vim.fn.delete(tmp, "rf")
print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
