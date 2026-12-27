-- Prints the live sessions for the shell's picker (nvl in bling.sh). Run with
-- nvim -l, which starts without the rest of this config.
local live = require("distky.live_sessions")
local lines
live.snapshot(function(info)
	lines = live.shell_lines(info)
end)
vim.wait(3000, function()
	return lines ~= nil
end, 5)
for _, line in ipairs(lines or {}) do
	io.stdout:write(line, "\n")
end
