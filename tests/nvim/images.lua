-- Remote images are never downloaded (lua/distky/ui/images.lua), against the real snacks.nvim.
-- Run from the repo root:  nvim --headless -l tests/nvim/images.lua
---@diagnostic disable: duplicate-set-field -- stand-ins replace real functions
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
-- The runtimepath loader runs before package.path, so put the source tree first
-- or require() finds the deployed ~/.config/nvim copy instead.
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. repo .. "/dot_config/nvim/lua/?/init.lua;" .. package.path

local snacks = vim.fn.stdpath("data") .. "/lazy/snacks.nvim"
if not vim.uv.fs_stat(snacks) then
	print("0 passed, snacks.nvim is not installed")
	os.exit(0)
end
vim.opt.rtp:append(snacks)

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end

local tmp = vim.uv.fs_realpath(vim.fn.tempname():match("^(.*)/")) .. "/images"
vim.fn.mkdir(tmp .. "/bin", "p")
-- Stand-ins for what snacks downloads with
for _, tool in ipairs({ "curl", "wget" }) do
	vim.fn.writefile({ "#!/bin/sh", "echo ran >> " .. tmp .. "/ran", "exit 1" }, tmp .. "/bin/" .. tool)
	vim.uv.fs_chmod(tmp .. "/bin/" .. tool, 493) -- 755
end
vim.env.PATH = tmp .. "/bin:" .. vim.env.PATH
vim.notify = function() end

local resolve = require("distky.ui.images").resolve
require("snacks").setup({ image = { enabled = true, resolve = resolve, cache = tmp .. "/cache" } })
local buf = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_name(buf, tmp .. "/README.md")

-- Whether showing an image address in a document downloads something
local function downloads(address)
	vim.fn.delete(tmp .. "/ran")
	local src = Snacks.image.doc.resolve(buf, address)
	local convert = Snacks.image.convert.convert({ src = src })
	convert:run()
	vim.wait(3000, function()
		return convert:done()
	end, 20)
	return vim.uv.fs_stat(tmp .. "/ran") ~= nil
end

for _, address in ipairs({
	"https://example.invalid/a.png",
	"HTTP://example.invalid/a.png",
	"ftp://example.invalid/a.png",
	"file://http://example.invalid/a.png",
	"file://%2568ttp://example.invalid/a.png",
	"%68ttps://example.invalid/a.png",
}) do
	check("doesn't download " .. address, downloads(address), false)
end
Snacks.image.config.resolve = nil
check("snacks alone would", downloads("https://example.invalid/b.png"), true)
Snacks.image.config.resolve = resolve

vim.fn.writefile({ "x" }, tmp .. "/local.png")
check("local images are found as before", Snacks.image.doc.resolve(buf, "local.png"), tmp .. "/local.png")

vim.fn.delete(tmp, "rf")
print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
