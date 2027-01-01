-- What closing this Neovim, or its buffers, would lose: unsaved edits and running
-- terminals. Ask here before anything that closes them.
local M = {}

function M.work()
	local work = { unsaved = 0, terminals = 0 }
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		local type = vim.bo[buf].buftype
		if type == "terminal" then
			if vim.fn.jobwait({ vim.bo[buf].channel }, 0)[1] == -1 then
				work.terminals = work.terminals + 1
			end
		elseif vim.bo[buf].modified and (type == "" or type == "acwrite") then
			work.unsaved = work.unsaved + 1
		end
	end
	return work
end

-- "2 unsaved files and 1 running terminal", or nil when nothing would be lost.
function M.describe(work)
	local parts = {}
	if work.unsaved > 0 then
		table.insert(parts, work.unsaved .. (work.unsaved == 1 and " unsaved file" or " unsaved files"))
	end
	if work.terminals > 0 then
		table.insert(parts, work.terminals .. (work.terminals == 1 and " running terminal" or " running terminals"))
	end
	return parts[1] and table.concat(parts, " and ")
end

-- Returns true, or false and why, for example a buffer without a file name.
function M.save_all()
	-- 'confirm' would ask about a read-only file, and another session may be waiting
	local confirm = vim.o.confirm
	vim.o.confirm = false
	local ok, err = pcall(vim.api.nvim_exec2, "silent wall", {})
	vim.o.confirm = confirm
	if not ok then
		return false, (tostring(err):gsub("^.-(E%d+:)", "%1"))
	elseif M.work().unsaved > 0 then
		return false, "some files are still unsaved"
	end
	return true
end

-- Ask what to do with `work` before `verb` ("stop it") happens to `name`. Calls
-- cb("save") or cb("discard"), also without a question when there is nothing to
-- lose, and never when the answer is Cancel.
function M.ask(name, work, verb, cb)
	local found = M.describe(work)
	if not found then
		return cb("discard")
	end
	local choices = { { text = "Cancel" } }
	if work.unsaved > 0 then
		table.insert(choices, { text = "Save all and " .. verb, answer = "save" })
		table.insert(choices, { text = "Discard the edits and " .. verb, answer = "discard" })
	else
		table.insert(choices, { text = "Close it and " .. verb, answer = "discard" })
	end
	vim.ui.select(choices, {
		prompt = name .. " has " .. found .. ":",
		format_item = function(choice)
			return choice.text
		end,
	}, function(choice)
		if choice and choice.answer then
			cb(choice.answer)
		end
	end)
end

return M
