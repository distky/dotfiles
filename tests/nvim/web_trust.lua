-- Whether an untrusted web project's own code runs (lua/distky/languages/web/trust.lua).
-- Run from the repo root:  nvim --headless -l tests/nvim/web_trust.lua
-- Projects carry fake tools that record that they ran.
---@diagnostic disable: duplicate-set-field -- stand-ins replace real functions
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
-- The runtimepath loader runs before package.path, so put the source tree first
-- or require() finds the deployed ~/.config/nvim copy instead.
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. repo .. "/dot_config/nvim/lua/?/init.lua;" .. package.path

local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")
tmp = assert(vim.uv.fs_realpath(tmp))
local plugins = vim.fn.stdpath("data") .. "/lazy/"

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end

local function write(rel, lines)
	local path = tmp .. "/" .. rel
	vim.fn.mkdir(vim.fs.dirname(path), "p")
	vim.fn.writefile(lines or {}, path)
	return path
end

local function buf(rel)
	return vim.fn.bufadd(write(rel))
end

-- Neovim's real trust database, in a folder of its own, and questions answered here.
vim.env.XDG_STATE_HOME = tmp .. "/state"
vim.fn.mkdir(vim.fn.stdpath("state"), "p")
assert(vim.startswith(vim.fn.stdpath("state"), tmp))
local asked, pending = {}, nil
vim.ui.select = function(choices, opts, cb)
	table.insert(asked, opts.prompt:match("([^/ …]+)%?$"))
	pending = function(text)
		pending = nil
		for _, choice in ipairs(choices) do
			if choice.text == text then
				return cb(choice)
			end
		end
		cb(nil)
	end
end
local confirmed = false
vim.fn.confirm = function()
	confirmed = true
	return 4 -- allow
end
vim.api.nvim_list_uis = function()
	return { {} }
end
vim.notify = function() end
local function wait_for_question()
	return vim.wait(300, function()
		return pending ~= nil
	end, 5)
end
local function reply(text)
	assert(pending, "no question to answer")(text)
end
local function recorded(name)
	local file = io.open(vim.fn.stdpath("state") .. "/trust")
	local text = file and file:read("*a") or ""
	return text:match("(%S+) " .. vim.pesc(tmp .. "/" .. name) .. "\n")
end

local trust = require("distky.languages.web.trust")

-- One question per project
vim.fn.mkdir(tmp .. "/repo/.git", "p")
write("repo/package.json", { "{}" })
write("repo/packages/a/package.json", { "{}" })
write("unpacked/package.json", { "{}" })
write("unpacked/sub/package.json", { "{}" })
check("a repository is one project", trust.root(tmp .. "/repo/packages/a/x.ts"), tmp .. "/repo")
check("given its own folder too", trust.root(tmp .. "/repo"), tmp .. "/repo")
check("without git, the topmost package", trust.root(tmp .. "/unpacked/sub/x.ts"), tmp .. "/unpacked")
check("a loose file has its folder", trust.root(write("loose/x.ts")), tmp .. "/loose")
local home = vim.uv.os_homedir
vim.uv.os_homedir = function()
	return tmp .. "/home"
end
write("home/package.json", { "{}" })
write("home/code/app/package.json", { "{}" })
check("never the home folder", trust.root(tmp .. "/home/code/app/x.ts"), tmp .. "/home/code/app")
vim.uv.os_homedir = home

vim.api.nvim_exec_autocmds("VimEnter", {})
local file = tmp .. "/repo/x.ts"
check("no answer yet is no", { trust.answer(file), trust.trusted(file) }, { nil, false })
trust.answer(tmp .. "/repo/packages/a/x.ts")
wait_for_question()
check("asks once", asked, { "repo" })
reply("Not now")
vim.wait(50)
check("not now is no, and not recorded", { trust.answer(file), recorded("repo") }, { false, nil })
vim.cmd.buffer(buf("repo/x.ts"))
vim.cmd("WebTrust")
wait_for_question()
check(":WebTrust asks again", { #asked, trust.answer(file) }, { 2, nil })
reply("Yes, always")
vim.wait(50)
check("yes is recorded", { trust.answer(file), recorded("repo") }, { true, "directory" })
package.loaded["distky.languages.web.trust"] = nil
trust = require("distky.languages.web.trust")
check("and remembered by the next Neovim", { trust.answer(file), #asked }, { true, 2 })

trust.answer(tmp .. "/unpacked/x.ts")
trust.answer(tmp .. "/loose/x.ts")
wait_for_question()
check("one question at a time", asked[#asked], "unpacked")
reply("No, never")
wait_for_question()
check("then the next", asked[#asked], "loose")
reply() -- closed without an answer
vim.wait(50)
check("never is recorded", { trust.answer(tmp .. "/unpacked/x.ts"), recorded("unpacked") }, { false, "!" })
check("closing it is not now", { trust.answer(tmp .. "/loose/x.ts"), recorded("loose") }, { false, nil })

-- A server's root can be another project, asked about after the file's own
vim.fn.mkdir(tmp .. "/outer/inner/.git", "p")
vim.fn.mkdir(tmp .. "/outer/.git", "p")
local inner = buf("outer/inner/x.ts")
vim.fn.bufload(inner)
local reattached = 0
require("distky.lsp.idle").reattach = function(b)
	reattached = reattached + (b == inner and 1 or 0)
	trust.gate(b, tmp .. "/outer")
end
trust.gate(inner, tmp .. "/outer")
wait_for_question()
reply("Not now")
wait_for_question()
check("asks about the server's root too", { asked[#asked], reattached }, { "outer", 1 })
reply("Not now")
vim.wait(50)
check("and its file is attached after that", { reattached, trust.gate(inner, tmp .. "/outer") }, { 2, false })

-- A session being restored: the question waits, and keys typed meanwhile are dropped
vim.fn.mkdir(tmp .. "/session/.git", "p")
vim.g.SessionLoad = 1
trust.answer(tmp .. "/session/x.ts")
check(
	"doesn't ask while a session loads",
	{ wait_for_question(), trust.answer(tmp .. "/session/x.ts") },
	{ false, nil }
)
vim.api.nvim_exec_autocmds("SessionLoadPost", {})
vim.g.SessionLoad = nil
vim.api.nvim_feedkeys("a", "t", false)
check("asks after it", { wait_for_question(), asked[#asked] }, { true, "session" })
check("typed keys are gone", vim.fn.getchar(0), 0)
reply()
vim.wait(50)
check("Neovim's one-key prompt is never shown", confirmed, false)

check("formatters find a package.json", trust.has_code(tmp .. "/unpacked/sub/x.md"), true)
for _, name in ipairs({ ".prettierrc", ".prettierrc.json", "prettier.config.mjs", "vite.config.ts", "bunfig.toml" }) do
	check("and " .. name, trust.has_code(write("code-" .. name .. "/" .. name)), true)
end

-- Which servers start, and which binaries they start
vim.opt.rtp:append(plugins .. "nvim-lspconfig")
local web = require("distky.languages.web")
if vim.uv.fs_stat(plugins .. "nvim-lspconfig") then
	local bin =
		{ "svelteserver", "tsc", "oxlint", "vscode-eslint-language-server", "tailwindcss-language-server", "prettier" }
	local function project(name)
		vim.fn.mkdir(tmp .. "/" .. name .. "/.git", "p")
		write(name .. "/package.json", {
			'{ "scripts": { "lint": "oxlint && eslint .", "format": "prettier -w ." }, "devDependencies": { "tailwindcss": "3" } }',
		})
		write(name .. "/eslint.config.js")
		write(name .. "/tailwind.config.js")
		for _, tool in ipairs(bin) do
			local path = write(name .. "/node_modules/.bin/" .. tool, {
				"#!/bin/sh",
				"echo " .. tool .. " >> " .. tmp .. "/" .. name .. "/ran",
				"echo Version 7.1.2",
			})
			vim.uv.fs_chmod(path, 493) -- 755
		end
	end
	local function start(name, choice)
		trust.answer(tmp .. "/" .. name)
		if choice and wait_for_question() then
			reply(choice)
			vim.wait(50)
		end
		local app = buf(name .. "/src/App.svelte")
		local roots, commands = {}, {}
		local rpc_start = vim.lsp.rpc.start
		for _, server in ipairs({ "svelte", "tsc", "oxlint", "eslint", "tailwindcss" }) do
			local config = web.servers[server]
			config.root_dir(app, function(root)
				roots[server] = root
			end)
			if roots[server] and config.cmd then
				vim.lsp.rpc.start = function(cmd)
					commands[server] = (cmd[1]:gsub(vim.pesc(tmp .. "/"), ""))
					return {} -- a client, which tsc's config wraps
				end
				config.cmd({}, { root_dir = roots[server] })
				vim.lsp.rpc.start = rpc_start
			end
		end
		local started = vim.tbl_keys(roots)
		table.sort(started)
		local params = {}
		web.servers.svelte.before_init(params, { root_dir = tmp .. "/" .. name })
		return {
			started = started,
			commands = commands,
			svelte = params.initializationOptions.isTrusted,
			formatters = web.formatters.svelte(app),
			ran = vim.uv.fs_stat(tmp .. "/" .. name .. "/ran") ~= nil,
		}
	end
	project("cloned")
	check("before the answer nothing starts", start("cloned"), {
		started = {},
		commands = {},
		svelte = false,
		formatters = {},
		ran = false,
	})
	check("an untrusted project runs nothing of its own", start("cloned", "Not now"), {
		started = { "svelte", "tsc" },
		commands = { svelte = "svelteserver", tsc = "tsc" },
		svelte = false,
		formatters = {},
		ran = false,
	})
	project("mine")
	check("a trusted one uses its own tools", start("mine", "Yes, always"), {
		started = { "eslint", "oxlint", "svelte", "tailwindcss", "tsc" },
		commands = { svelte = "mine/node_modules/.bin/svelteserver", tsc = "mine/node_modules/.bin/tsc" },
		svelte = true,
		formatters = { "prettier" },
		ran = true, -- tsc, for its version
	})

	-- A lockfile further up makes nvim-lspconfig pick the outer project's root
	write("mine/bun.lock")
	vim.fn.mkdir(tmp .. "/mine/vendor/cloned/.git", "p")
	write("mine/vendor/cloned/package.json", { "{}" })
	local nested = buf("mine/vendor/cloned/App.svelte")
	trust.answer(tmp .. "/mine/vendor/cloned")
	wait_for_question()
	reply("Not now")
	vim.wait(50)
	local root
	web.servers.svelte.root_dir(nested, function(dir)
		root = dir
	end)
	check("a trusted server never takes an untrusted project's file", root, nil)
else
	print("skip  nvim-lspconfig is not installed")
end

vim.fn.delete(tmp, "rf")
print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
