-- Dockerfiles: dockerls for completion, hover, diagnostics and formatting (no
-- formatter here, so the formatting owner falls back to the server).
local M = {}

---Name the language of a hover's examples: dockerls leaves it out, so they had
---one color. It also ends ONBUILD's without a line break, which left it open.
---after/queries/dockerfile gives them the colors dockerls gives the file.
---@param text string
---@return string
function M.label_examples(text)
	return (text:gsub("```\n(.-)\n?```", "```dockerfile\n%1\n```"))
end

local function fix_hover(client)
	local request = client.request
	client.request = function(self, method, params, handler, bufnr)
		if method == "textDocument/hover" and handler then
			local answer = handler
			handler = function(err, result, ...)
				local contents = result and result.contents
				if type(contents) == "table" and contents.kind == "markdown" then
					contents.value = M.label_examples(contents.value)
				end
				return answer(err, result, ...)
			end
		end
		return request(self, method, params, handler, bufnr)
	end
end

M.servers = {
	dockerls = { on_init = fix_hover },
}
M.parsers = { "dockerfile" }

return M
