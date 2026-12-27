-- Finding and starting Java tests (lua/distky/languages/java/tests.lua).
-- Run from the repo root:  nvim --headless -l tests/nvim/java_tests.lua
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
-- The runtimepath loader runs before package.path, so put the source tree first
-- or require() finds the deployed ~/.config/nvim copy instead.
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. package.path

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end

local tests = require("distky.languages.java.tests")
local function buffer(text)
	local buf = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(text, "\n"))
	return buf
end

local buf = buffer([[
package com.example;

import org.junit.jupiter.api.Test;

class CartTest {

	@Test
	void adds() {
		int a = 1;
	}

	void helper() {
	}

	@Nested
	class WhenEmpty {
		@org.junit.jupiter.params.ParameterizedTest
		void rejects(int n) {
		}
	}
}]])
local function at(line)
	return tests.find(buf, line - 1)
end
check("in a test", at(9), { class = "com.example.CartTest", method = "adds" })
check("on its annotation", at(7), { class = "com.example.CartTest", method = "adds" })
check("in a helper, only the class", at(12), { class = "com.example.CartTest" })
check("above the class", at(1), { class = "com.example.CartTest" })
check("nested", at(18), { class = "com.example.CartTest$WhenEmpty", method = "rejects" })
check("no tests, no entries", tests.configurations(buffer("class Main {\n\tvoid run() {}\n}"), 1, "/x"), {})
check(
	"menu entries",
	vim.tbl_map(function(c)
		return c.name
	end, tests.configurations(buf, 8, "/x")),
	{ "Debug this test: adds", "Debug this test class: CartTest" }
)

local top = vim.uv.fs_realpath(vim.fn.tempname():match("^(.*)/")) .. "/ws"
local function project(files)
	vim.fn.delete(top, "rf")
	for _, file in ipairs(files) do
		vim.fn.mkdir(vim.fs.dirname(top .. "/" .. file), "p")
		vim.fn.writefile({}, top .. "/" .. file)
	end
end
local ws = { folders = { top } }
local test = { class = "a.CartTest", method = "adds" }

project({ "mvnw", "shop/cart/pom.xml" })
local argv, cwd, port = assert(tests.command(ws, top, test, 20001))
check("maven", { argv[2], argv[3], argv[4], #argv, cwd }, { "mvnw", "test", "-Dtest=a.CartTest#adds", 5, top })
check("maven waits on the given port", { argv[5]:match(":(%d+)$"), port }, { "20001", 20001 })
argv, cwd = assert(tests.command(ws, top .. "/shop/cart", test, 20001))
check("maven module", { argv[6], argv[7], argv[8], cwd }, { "-pl", "shop/cart", "-am", top })
project({ "gradlew", "shop/cart/build.gradle" })
argv, cwd, port = assert(tests.command(ws, top .. "/shop/cart", test, 20001))
check("gradle module, on Gradle's own port", { argv, cwd, port }, {
	{ "sh", "gradlew", ":shop:cart:cleanTest", ":shop:cart:test", "--tests", "a.CartTest.adds", "--debug-jvm" },
	top,
	5005,
})
argv = assert(tests.command({ folders = { top }, offline = true }, top .. "/shop/cart", test, 20001))
check("gradle offline", argv[#argv], "--offline")
project({ "pom.xml" })
check("no wrapper", (tests.command(ws, top, test, 20001)), nil)
vim.fn.delete(top, "rf")

print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
