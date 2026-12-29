-- Colors for application*.yml with Maven's placeholders: `name: @project.name@`.
--
-- Maven replaces them while building, but until then the file isn't valid YAML: a
-- plain value can't start with "@". The parser gives up there, which leaves the
-- rest of the file without colors. So it isn't shown that one character.
local M = {}

local ns = vim.api.nvim_create_namespace("distky_maven_placeholders")
local watched = {} -- buffer -> true

---Column (from 0) of the "@" that starts the line's value, if one does.
local function placeholder(line)
	local at = line:match("^[%s%-]*[%w_.%-%[%]'\"/]+:%s+()@") or line:match("^%s*%-%s+()@")
	return at and at - 1
end

local function update(bufnr)
	local parser = vim.treesitter.get_parser(bufnr, "yaml", { error = false })
	if not parser then
		return
	end
	vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
	local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
	local ranges, from = {}, { 0, 0, 0 }
	local offset = 0
	for i, line in ipairs(lines) do
		local col = placeholder(line)
		if col then
			local row, byte = i - 1, offset + col
			table.insert(ranges, { from[1], from[2], from[3], row, col, byte })
			from = { row, col + 1, byte + 1 }
			vim.api.nvim_buf_set_extmark(bufnr, ns, row, col, { end_col = col + 1, hl_group = "@string.yaml" })
		end
		offset = offset + #line + 1
	end
	if #ranges > 0 then
		table.insert(ranges, { from[1], from[2], from[3], #lines, 0, offset })
	end
	parser:set_included_regions({ ranges }) -- an empty one is the whole file
end

---Keep the buffer's placeholders from its YAML parser, now and after every change.
function M.watch(bufnr)
	update(bufnr)
	if watched[bufnr] then
		return
	end
	watched[bufnr] = vim.api.nvim_buf_attach(bufnr, false, {
		on_lines = function()
			update(bufnr)
		end,
		on_reload = function()
			update(bufnr)
		end,
		on_detach = function()
			watched[bufnr] = nil
		end,
	}) or nil
end

return M
