-- Hovers in Dockerfiles (languages/docker.lua, after/queries/dockerfile).
-- Run from the repo root:  nvim --headless -l tests/nvim/docker.lua
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
-- The runtimepath loader runs before package.path, so put the source tree first
-- or require() finds the deployed ~/.config/nvim copy instead.
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. package.path

local docker = require("distky.languages.docker")

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end

check(
	"an example gets its language",
	docker.label_examples("Text `FROM`.\n\n```\nFROM a\nFROM b\n```\n\n[Docs](x)"),
	"Text `FROM`.\n\n```dockerfile\nFROM a\nFROM b\n```\n\n[Docs](x)"
)
check(
	"an example that ends without a line break is closed",
	docker.label_examples("```\nONBUILD RUN a```\n\n[Docs](x)"),
	"```dockerfile\nONBUILD RUN a\n```\n\n[Docs](x)"
)
check(
	"every example is labelled, and only where it opens",
	docker.label_examples("```\nA\n```\ntext\n```\nB\n```"),
	"```dockerfile\nA\n```\ntext\n```dockerfile\nB\n```"
)
check("text without an example stays", docker.label_examples("Just `text`"), "Just `text`")

print(("\n%d passed, %d failed"):format(passed, failures))
os.exit(failures == 0 and 0 or 1)
