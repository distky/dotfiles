-- Names the language of the examples in jdtls's hovers, which had one color.
-- jdtls turns a Javadoc's <pre> into a fence without a language, or, for the
-- JDK's own classes, into indented text.
local M = {}

---The language of an example, or "" when it doesn't look like one we know.
local function language(code)
	if code:match("^%s*<[%a!?]") then
		return "xml"
	end
	for line in vim.gsplit(code, "\n") do
		if line:match("[;{]%s*$") or line:match("[;{]%s*//") or line:match("^%s*@%u") or line:match("^%s*//") then
			return "java"
		end
	end
	return ""
end

---@param text string
---@return string
function M.label_examples(text)
	local out, lines = {}, vim.split(text, "\n")
	local previous = "" -- the last line of text that isn't blank
	local i = 1
	while i <= #lines do
		local line = lines[i]
		local first, code = i, nil
		if line:match("^```") then
			i = i + 1
			while lines[i] and not lines[i]:match("^```%s*$") do
				i = i + 1
			end
			if line:match("^```%s*$") and lines[i] then
				code = vim.list_slice(lines, first + 1, i - 1)
			end
		elseif
			line:match("^    %s*[^%s*%-+]")
			and (lines[i - 1] or ""):match("^%s*$")
			and not previous:match("^%s*[*%-+] ") -- a list item's next paragraph
			and not previous:match("^%s")
		then
			local last = i
			while lines[i + 1] and (lines[i + 1]:match("^    ") or lines[i + 1]:match("^%s*$")) do
				i = i + 1
				last = lines[i]:match("%S") and i or last
			end
			i = last
			local block = vim.list_slice(lines, first, last)
			if language(table.concat(block, "\n")) ~= "" then
				code = block
			end
		end
		if code then
			table.insert(out, "```" .. language(table.concat(code, "\n")))
			vim.list_extend(out, code)
			table.insert(out, "```")
		else
			vim.list_extend(out, lines, first, math.min(i, #lines))
		end
		previous = line:match("%S") and line or previous
		i = i + 1
	end
	return table.concat(out, "\n")
end

return M
