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

M.servers = {
	dockerls = {
		on_init = function(client)
			require("distky.lsp_hover").correct(client, M.label_examples)
		end,
	},
}
M.parsers = { "dockerfile" }

return M
