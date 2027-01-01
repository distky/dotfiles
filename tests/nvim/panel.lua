-- The floating panel (lua/distky/ui/panel.lua): picking a line. Its window, busy line
-- and closing are covered by the container panel's tests (container.lua).
-- Run from the repo root:  nvim --headless -l tests/nvim/panel.lua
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

local panel = require("distky.ui.panel")
check("ages", { panel.age(5), panel.age(300), panel.age(7500) }, { "5s", "5m", "2h 5m" })

vim.o.columns, vim.o.lines = 60, 40
local names = { "one", "two", "three" }
local ran
local win = panel.open({
	title = "demo",
	filetype = "demo",
	snapshot = function(cb)
		cb({})
	end,
	render = function()
		local lines, items = { "" }, {}
		for _, name in ipairs(names) do
			table.insert(lines, name)
			items[#lines] = { id = name }
		end
		vim.list_extend(lines, { "", "help" })
		return lines, {}, items
	end,
	actions = {
		x = {
			run = function(done, _, item)
				ran = item and item.id or "nothing"
				done()
			end,
		},
	},
})
local function press(keys)
	vim.api.nvim_feedkeys(keys, "xm", false)
	vim.api.nvim_exec_autocmds("CursorMoved", { buffer = vim.api.nvim_win_get_buf(win) })
end
local function run()
	ran = nil
	press("x")
	vim.wait(1000, function()
		return ran ~= nil
	end)
	return ran
end

check("starts on the first item", run(), "one")
press("j")
check("j picks the next one", run(), "two")
press("G")
check("the help line can't be picked", run(), "three")
press("gg")
press("j")
table.insert(names, 1, "zero")
run()
check("a refresh keeps the picked item when lines move", run(), "two")
table.remove(names, 3)
run()
check("and takes a neighbor when it is gone", run() ~= "nothing", true)
names = {}
run()
check("an empty list has nothing to pick", { run(), vim.wo[win].cursorline }, { "nothing", false })

print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
