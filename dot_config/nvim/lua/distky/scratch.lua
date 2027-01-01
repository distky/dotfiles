-- Scratch buffers that run (snacks.scratch): <CR> sends the buffer, or the selected
-- lines, to the program its language pack names in `runners`, and the output opens
-- below. Lua is snacks' own and runs inside Neovim.
--
-- The code goes in through stdin, so imports are found from the current folder and
-- not from where the scratch file is kept. That can run the project's own code
-- (bunfig.toml, a module named like a standard one), so a project that isn't
-- trusted is left out: the code then runs in an empty folder.
local M = { dir = vim.fs.joinpath(vim.fn.stdpath("data"), "scratch") }

local MAX_LINES = 5000 -- an endless loop that prints is stopped here

local job -- the running program
local output -- its buffer

-- Whether a file is a scratch buffer's, which belongs to no project.
function M.owns(path)
	return vim.startswith(vim.fs.normalize(path) .. "/", vim.fs.normalize(M.dir) .. "/")
end

local function notify(message, level)
	vim.notify(message, level or vim.log.levels.INFO, { title = "Scratch" })
end

-- With what it started itself: each program leads a process group of its own.
local function kill(running)
	pcall(vim.uv.kill, -running.pid, "sigkill")
end

function M.stop()
	if job then
		kill(job)
		job = nil
	end
end

local function close_output()
	M.stop()
	if output and vim.api.nvim_buf_is_valid(output) then
		vim.api.nvim_buf_delete(output, { force = true })
	end
	output = nil
end

local function open_output()
	close_output()
	local buf = vim.api.nvim_create_buf(false, true)
	vim.bo[buf].bufhidden = "wipe"
	local height = math.max(5, math.floor(vim.o.lines * 0.28))
	local win = vim.api.nvim_open_win(buf, false, { split = "below", win = -1, height = height })
	vim.wo[win].winfixheight = true
	vim.wo[win].number = false
	vim.wo[win].relativenumber = false
	vim.keymap.set("n", "q", "<cmd>close<CR>", { buffer = buf, desc = "Close the output" })
	vim.api.nvim_create_autocmd("BufWipeout", {
		buffer = buf,
		callback = function()
			if output == buf then
				output = nil
				M.stop()
			end
		end,
	})
	output = buf
	return buf
end

-- Add text at the end; a chunk can stop in the middle of a line.
local function append(buf, text)
	if not vim.api.nvim_buf_is_valid(buf) then
		return
	end
	local last = vim.api.nvim_buf_get_lines(buf, -2, -1, false)[1] or ""
	vim.api.nvim_buf_set_text(buf, -1, #last, -1, #last, vim.split(text, "\n"))
	for _, win in ipairs(vim.fn.win_findbuf(buf)) do
		vim.api.nvim_win_set_cursor(win, { vim.api.nvim_buf_line_count(buf), 0 })
	end
end

-- The folder to run in, or nil while the trust question is open.
local function folder()
	local trust = require("distky.languages.web.trust")
	local cwd = vim.fs.normalize(assert(vim.uv.cwd()))
	local project = vim.fs.root(cwd, { ".git", "pyproject.toml" }) or trust.has_code(cwd)
	if project and cwd ~= vim.fs.normalize(assert(vim.uv.os_homedir())) then
		local answer = trust.answer(cwd)
		if answer == nil then
			return nil
		elseif answer then
			return cwd
		end
	end
	local empty = vim.fn.tempname()
	vim.fn.mkdir(empty, "p")
	return empty, project and "outside the project, which isn't trusted (:WebTrust asks again)" or nil
end

-- The selected lines or all of them, after as many empty ones as keep an error's
-- line number right.
local function code(buf)
	local first, last = 1, vim.api.nvim_buf_line_count(buf)
	if vim.fn.mode():find("^[vV\22]") then
		first, last = vim.fn.line("v"), vim.fn.line(".")
		if first > last then
			first, last = last, first
		end
	end
	local lines = vim.api.nvim_buf_get_lines(buf, first - 1, last, false)
	return ("\n"):rep(first - 1) .. vim.text.indent(0, table.concat(lines, "\n")) .. "\n"
end

function M.run(buf, argv)
	if vim.fn.executable(argv[1]) == 0 then
		return notify(argv[1] .. " isn't installed", vim.log.levels.ERROR)
	end
	local cwd, note = folder()
	if not cwd then
		return notify("Answer the question about this project, then press Enter again")
	end
	local text = code(buf)
	local out = open_output()
	if note then
		append(out, "[" .. note .. "]\n")
	end

	local started = vim.uv.hrtime()
	local this
	local count, full = 0, false
	local receive = function(_, data)
		if not data or full then
			return
		end
		local _, more = data:gsub("\n", "")
		count = count + more
		if count > MAX_LINES then
			full = true
			kill(this)
		end
		vim.schedule(function()
			if output == out then
				append(out, data)
			end
		end)
	end
	this = vim.system(argv, {
		cwd = cwd,
		env = { NO_COLOR = "1" },
		stdin = text,
		stdout = receive,
		stderr = receive,
		detach = true, -- its own process group, for kill()
	}, function(result)
		vim.schedule(function()
			if job == this then
				job = nil
			end
			if output ~= out then
				return
			end
			local how = full and ("stopped: more than %d lines"):format(MAX_LINES)
				or result.code == 0 and result.signal == 0 and "done"
				or result.signal ~= 0 and "stopped"
				or "failed with code " .. result.code
			local tail = vim.api.nvim_buf_get_lines(out, -2, -1, false)[1]
			append(out, ("%s[%s in %.1f s]"):format(tail == "" and "" or "\n", how, (vim.uv.hrtime() - started) / 1e9))
		end)
	end)
	job = this
end

-- Give snacks the packs' runners. On first use: reading the packs at startup is slow.
local ready = false
local function setup()
	if ready then
		return
	end
	ready = true
	local by_ft = {}
	for ft, argv in pairs(require("distky.languages").runners) do
		by_ft[ft] = {
			keys = {
				run = {
					"<cr>",
					function(self)
						M.run(self.buf, argv)
					end,
					desc = "Run",
					mode = { "n", "x" },
				},
			},
			on_close = close_output,
		}
	end
	Snacks.config.scratch = vim.tbl_deep_extend("force", Snacks.config.scratch or {}, { win_by_ft = by_ft })
	vim.api.nvim_create_autocmd("VimLeavePre", { callback = M.stop })
end

function M.open()
	setup()
	Snacks.scratch()
end

function M.select()
	setup()
	Snacks.scratch.select()
end

return M
