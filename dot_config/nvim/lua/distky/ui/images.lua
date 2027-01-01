-- Images in buffers are drawn by snacks.nvim, which downloads remote ones as soon
-- as a document shows them. That tells whoever wrote it when and from where it was
-- read, so only local images are drawn.
local M = {}

-- One transparent pixel. A missing file would raise an error for every image.
local PIXEL = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="

local function blank()
	local path = vim.fs.joinpath(vim.fn.stdpath("cache"), "blocked-image.png")
	if not vim.uv.fs_stat(path) then
		vim.fn.mkdir(vim.fs.dirname(path), "p")
		local file = assert(io.open(path, "wb"))
		file:write(vim.base64.decode(PIXEL))
		file:close()
	end
	return path
end

-- For snacks' image.resolve: what to draw for `src`, or nil for its own lookup.
-- Asks snacks what the address becomes, since file://http://… becomes a remote one.
function M.resolve(_, src)
	local convert = require("snacks.image.convert")
	return convert.is_uri(convert.norm(src)) and blank() or nil
end

return M
