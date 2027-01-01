-- Running scratch buffers (lua/distky/scratch.lua), with bun and python3 when installed.
-- Run from the repo root:  nvim --headless -l tests/nvim/scratch.lua
---@diagnostic disable: duplicate-set-field -- stand-ins replace real functions
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. repo .. "/dot_config/nvim/lua/?/init.lua;" .. package.path

local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp .. "/project/node_modules/foo", "p")
tmp = assert(vim.uv.fs_realpath(tmp))

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end

local said
vim.notify = function(message)
	said = message
end

local trust = require("distky.languages.web.trust")
local scratch = require("distky.scratch")
local real_answer = trust.answer
check("a scratch file is never asked about", real_answer(scratch.dir .. "/ab.typescript"), false)
check("its folder's neighbours aren't scratch files", scratch.owns(scratch.dir .. "-other/a.ts"), false)

local answer = true
trust.answer = function()
	return answer
end

vim.fn.writefile({ "{}" }, tmp .. "/project/package.json")
vim.fn.writefile({ "module.exports = 42" }, tmp .. "/project/node_modules/foo/index.js")
vim.fn.writefile({ "value = 7" }, tmp .. "/project/mine.py")
vim.api.nvim_set_current_dir(tmp .. "/project")

local function text()
	for _, win in ipairs(vim.api.nvim_list_wins()) do
		local buf = vim.api.nvim_win_get_buf(win)
		if vim.bo[buf].buftype == "nofile" and vim.bo[buf].bufhidden == "wipe" then
			return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n"), win
		end
	end
	return ""
end
local function run(lines, argv, before)
	vim.cmd("enew!")
	vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
	if before then
		vim.cmd("normal! " .. before)
	end
	scratch.run(0, argv)
	vim.wait(8000, function()
		return text():find("%[[^%[]+ in [%d.]+ s%]$") ~= nil
	end, 20)
	vim.cmd("normal! \27")
	return text()
end

local cat = { "cat" }
check("the output and the result show", run({ "one", "two" }, cat):find("^one\ntwo\n%[done in") ~= nil, true)
check("only the selected lines run, at their own line numbers", run({ "a", "  b", "  c", "d" }, cat, "ggjVj"):find("^\nb\nc\n%[done") ~= nil, true)
check("a failure says its code", run({ "exit 3" }, { "sh" }):find("failed with code 3", 1, true) ~= nil, true)
check("endless output is stopped", run({ "yes" }, { "sh" }):find("stopped: more than 5000 lines", 1, true) ~= nil, true)

scratch.run(0, { "sh", "-c", "sleep 60 & echo $!; wait" })
vim.wait(3000, function()
	return text():find("%d+\n") ~= nil
end, 20)
local out, win = text()
local pid = tonumber(out:match("%d+"))
vim.api.nvim_win_close(win, true)
vim.wait(2000, function()
	return vim.uv.kill(pid, 0) ~= 0
end, 20)
check("closing the output stops the program", vim.uv.kill(pid, 0) ~= 0, true)

run({ "" }, { "sh", "-c", "pwd -P" })
check("a trusted project runs in its folder", text():find(tmp .. "/project\n", 1, true), 1)
answer = false
run({ "" }, { "sh", "-c", "pwd -P" })
check("an untrusted one runs elsewhere, and says so", { text():find("isn't trusted", 1, true) ~= nil, text():find(tmp .. "/project\n", 1, true) ~= nil }, { true, false })
answer = nil
said = nil
scratch.run(0, { "sh", "-c", "touch " .. tmp .. "/ran" })
vim.wait(200)
check("nothing runs while the question is open", { said ~= nil, vim.uv.fs_stat(tmp .. "/ran") ~= nil }, { true, false })
answer = true

local runners = require("distky.languages").runners
if vim.fn.executable("bun") == 1 then
	local got = run({ 'import foo from "foo"', "const n: number = foo", "console.log(n)" }, runners.typescript)
	check("TypeScript runs, with the project's packages", got:find("^42\n") ~= nil, true)
end
if vim.fn.executable("python3") == 1 then
	check("Python runs, with the project's modules", run({ "import mine", "print(mine.value)" }, runners.python):find("^7\n") ~= nil, true)
	check("and its errors name the right line", run({ "x = 1", "  1/0" }, runners.python, "G"):find("line 2", 1, true) ~= nil, true)
end

vim.api.nvim_set_current_dir(repo)
vim.fn.delete(tmp, "rf")
print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
