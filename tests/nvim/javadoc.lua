-- Examples in Java hovers (languages/java/javadoc.lua, lsp/hover.lua).
-- Run from the repo root:  nvim --headless -l tests/nvim/javadoc.lua
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. package.path

local label = require("distky.languages.java.javadoc").label_examples
local hover = require("distky.lsp.hover")

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end
local function same(name, text)
	check(name, label(text), text)
end

check("a fence of Java", label("Text:\n\n```\n @Bean\n public A a() {\n }\n```\n\nMore"), "Text:\n\n```java\n @Bean\n public A a() {\n }\n```\n\nMore")
check("a fence of XML", label("```\n <beans>\n </beans>\n```"), "```xml\n <beans>\n </beans>\n```")
check("every fence", label("```\na();\n```\ntext\n```\nb();\n```"), "```java\na();\n```\ntext\n```java\nb();\n```")
same("a fence of something else", "```\nserver.port=${PORT}\n```")
same("a fence that has a language", "```kotlin\nval a = b;\n```")
same("a fence that isn't closed", "```\na();")
check(
	"the JDK's indented example",
	label("Example:\n\n        int sum = a.stream()\n\n                   .sum();\n\nIn this"),
	"Example:\n\n```java\n        int sum = a.stream()\n\n                   .sum();\n```\n\nIn this"
)
same("a See Also list", "See Also:\n\n    * [`Formatter`](x);")
same("a list item's second paragraph", "* one\n\n    more on it;\n")
same("indented text under a parameter", "Parameters:  \n`a` - first\n    second;")
same("plain text", "Just `text`;")

local java = { language = "java", value = "A" }
check("contents in parts", hover.apply({ java, "```\na();\n```" }, label), { java, "```java\na();\n```" })
check("contents as Markdown", hover.apply({ kind = "markdown", value = "```\na();\n```" }, label).value, "```java\na();\n```")
check("contents as text", hover.apply("```\na();\n```", label), "```java\na();\n```")
check("contents with a language", hover.apply(vim.deepcopy(java), label), java)

print(("\n%d passed, %d failed"):format(passed, failures))
os.exit(failures == 0 and 0 or 1)
