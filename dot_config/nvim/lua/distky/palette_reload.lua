-- Takes over new colors while Neovim runs: when palette.lua is replaced (a palette
-- switch, `chezmoi apply`), the colorscheme loads again. Nothing else does, so
-- debug sessions, language servers, terminals and unsaved text aren't touched.
local M = {}

local MODULE = "distky.palette"
local SETTLE_MS = 100 -- one write arrives as several events

local watcher, timer

-- The palette in `path`, or nothing while it is missing, half written or broken.
local function read(path)
	local chunk = loadfile(path)
	local ok, palette = pcall(chunk or error)
	if ok and type(palette) == "table" and type(palette.dark) == "table" and type(palette.light) == "table" then
		return palette
	end
end

local function reload(path)
	local before, palette = package.loaded[MODULE], read(path)
	if not palette or vim.deep_equal(palette, before) then
		return
	end
	package.loaded[MODULE] = palette
	if vim.g.colors_name ~= "palette" then
		return -- another colorscheme was chosen by hand
	end
	local ok, err = pcall(vim.cmd.colorscheme, "palette")
	if not ok then
		package.loaded[MODULE] = before
		pcall(vim.cmd.colorscheme, "palette")
		vim.notify("The new palette doesn't load, so the old one stays:\n" .. err, vim.log.levels.WARN)
	end
end

function M.stop()
	for _, handle in pairs({ watcher, timer }) do
		handle:stop()
		handle:close()
	end
	watcher, timer = nil, nil
end

function M.setup()
	M.stop()
	local path = vim.api.nvim_get_runtime_file("lua/distky/palette.lua", false)[1]
	path = path and vim.uv.fs_realpath(path)
	if not path then
		return
	end
	watcher, timer = assert(vim.uv.new_fs_event()), assert(vim.uv.new_timer())
	-- The folder, not the file: chezmoi replaces the file, which ends a watch on it.
	watcher:start(vim.fs.dirname(path), {}, function(err, name)
		if not err and timer and (not name or vim.fs.basename(name) == "palette.lua") then
			timer:start(SETTLE_MS, 0, vim.schedule_wrap(function()
				reload(path)
			end))
		end
	end)
end

return M
