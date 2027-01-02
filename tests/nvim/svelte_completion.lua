-- What completion leaves out inside a Svelte <script> and a tag's attributes (lua/distky/plugins/blink-cmp.lua).
-- Run from the repo root:  nvim --headless -l tests/nvim/svelte_completion.lua
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
vim.opt.rtp:append(vim.fn.stdpath("data") .. "/site") -- the installed svelte parser

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end

local spec = dofile(repo .. "/dot_config/nvim/lua/distky/plugins/blink-cmp.lua")
local transform = spec.opts.sources.providers.lsp.transform_items

local items = {
	{ label = "div", client_name = "emmet_ls" },
	{ label = "Card", client_name = "svelte", data = { name = "Card__SvelteComponent_", source = "./Card.svelte" } },
	{ label = "Used", client_name = "svelte", data = { name = "Used" } },
	{ label = "tick", client_name = "svelte", data = { name = "tick", source = "svelte" } },
}
local all, script = { "div", "Card", "Used", "tick" }, { "Used", "tick" }

-- "|" is the cursor
local function run(text, filetype, given)
	local lines = vim.split(text, "\n")
	local row, col
	for i, line in ipairs(lines) do
		local at = line:find("|", 1, true)
		if at then
			row, col, lines[i] = i, at - 1, line:sub(1, at - 1) .. line:sub(at + 1)
		end
	end
	local buf = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	vim.bo[buf].filetype = filetype or "svelte"
	return vim.tbl_map(function(item)
		return item.label
	end, transform({ bufnr = buf, cursor = { row, col } }, given or items)),
		buf,
		{ row, col }
end

local function labels(...)
	return (run(...))
end

check("instance script", labels('<script lang="ts">\n  const a = Ca|\n</script>\n<p></p>'), script)
check("module script", labels("<script module>\n  Ca|\n</script>"), script)
check("empty script", labels("<script>|</script>"), script)
check("empty line", labels("<script>\n|\n</script>"), script)
check("incomplete code", labels("<script>\n  function f( {|\n</script>\n<p></p>"), script)
check("no closing tag yet", labels("<script>\n  Ca|"), script)
check("markup", labels("<script></script>\n<p>di|</p>"), all)
check("expression", labels("<p>{Ca|}</p>"), all)
check("style", labels("<style>\n  di|\n</style>"), all)
check("after the script", labels("<script></script>|"), all)
check("in the start tag", labels("<script |></script>"), { "Card", "Used", "tick" })
check("another filetype", labels("<script>\n  Ca|\n</script>", "html"), all)


local kind = vim.lsp.protocol.CompletionItemKind
local function item(label, item_kind, data, client)
	return { label = label, kind = item_kind, data = data, client_name = client or "svelte" }
end
local in_tag = {
	item("prop", kind.Field, { name = "prop" }),
	item("handler", kind.Method, { name = "handler" }),
	item("attr", kind.Property, { name = "attr" }),
	item("class", kind.Value),
	item("onclick", kind.Function),
	item("bind:", kind.Keyword),
	item("once", kind.Event),
	item("on:save"),
	item("alert", kind.Function, { name = "alert" }),
	item("await", kind.Keyword, { name = "await" }),
	item("window", kind.Variable, { name = "window" }),
	item("snip", kind.Snippet),
	item("emmet", kind.Property, nil, "emmet_ls"),
	item("tw", kind.Property, nil, "tailwindcss"),
}
local fields = { "prop", "handler", "attr", "class", "onclick", "bind:", "once", "on:save" }
local every = vim.tbl_map(function(i)
	return i.label
end, in_tag)
local providers = spec.opts.sources.per_filetype.svelte

local function place(name, text, want)
	local got, buf, cursor = run(text, nil, in_tag)
	check(name, got, want and fields or every)
	vim.api.nvim_set_current_buf(buf)
	vim.api.nvim_buf_set_lines(buf, -1, -1, false, {}) -- the cursor may sit past the text
	vim.wo.virtualedit = "onemore"
	vim.api.nvim_win_set_cursor(0, cursor)
	check(name .. ": sources", providers(), want and { "lsp" } or { inherit_defaults = true })
end

for name, text in pairs({
	["bare space"] = "<Button |>",
	["half a name"] = "<Button va|",
	["before another"] = '<div cl| class="x">',
	["several lines"] = "<Button\n  a={1}\n  |\n/>",
	["no > yet"] = "<Button |",
	["no > inside a div"] = "<div>\n  <Button a={1} |\n</div>",
	["no > before markup"] = "<Button |\n<p>x</p>",
	["no > in a block"] = "{#if x}\n<Button |\n{/if}",
	["after an arrow"] = "<Button onclick={() => a > b} |",
	["after a script"] = "<script></script>\n<input bind:value |",
	["a < in a value"] = '<Button title="<b>" |',
	["over 200 lines"] = "<Button\n" .. string.rep("  a={1}\n", 201) .. "  |\n/>",
}) do
	place(name, text, true)
end
for name, text in pairs({
	["handler expression"] = "<Button onclick={|}>",
	["spread"] = "<Button {...|}",
	["shorthand"] = "<Button {|}",
	["unfinished expression"] = "<Button a={x<y|",
	["quoted value"] = '<div class="|">',
	["unfinished value"] = '<div class="a |',
	["after ="] = "<Button a=|",
	["tag name"] = "<But|",
	["closing tag"] = "<p></p|",
	["text"] = "<p>di|</p>",
	["a < in text"] = "<p>a < b |</p>",
	["style rule"] = "<style>\n  a |\n</style>",
	["comment"] = "<!-- <Button | -->",
}) do
	place(name, text, false)
end

if failures > 0 then
	os.exit(1)
end
print(passed .. " passed")
