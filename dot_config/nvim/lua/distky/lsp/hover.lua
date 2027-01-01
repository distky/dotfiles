-- Corrects the Markdown of a server's hovers before Neovim shows it.
local M = {}

---@param contents any  a hover's contents, in any of the shapes LSP allows
---@param correct fun(markdown: string): string
function M.apply(contents, correct)
	if type(contents) == "string" then
		return correct(contents)
	elseif type(contents) ~= "table" then
		return contents
	elseif contents.kind == "markdown" then
		contents.value = correct(contents.value)
	elseif vim.islist(contents) then
		for i, part in ipairs(contents) do
			if type(part) == "string" then -- the others are code with a language
				contents[i] = correct(part)
			end
		end
	end
	return contents
end

---Pass every hover of a client through `correct`. Call it from on_init.
---@param client vim.lsp.Client
---@param correct fun(markdown: string): string
function M.correct(client, correct)
	local request = client.request
	client.request = function(self, method, params, handler, bufnr)
		if method == "textDocument/hover" and handler then
			local answer = handler
			handler = function(err, result, ...)
				if type(result) == "table" then
					result.contents = M.apply(result.contents, correct)
				end
				return answer(err, result, ...)
			end
		end
		return request(self, method, params, handler, bufnr)
	end
end

return M
