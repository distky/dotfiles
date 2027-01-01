-- Small editing comforts that belong to no plugin.
local group = vim.api.nvim_create_augroup("distky_core", { clear = true })

vim.api.nvim_create_autocmd("TextYankPost", {
	group = group,
	desc = "Flash the yanked text",
	callback = function()
		local flash = vim.hl.hl_op or vim.hl.on_yank -- renamed in Neovim 0.13
		flash()
	end,
})

vim.api.nvim_create_autocmd("BufReadPost", {
	group = group,
	desc = "Reopen a file where it was left",
	callback = function(ev)
		-- only the first read: `:edit` keeps the cursor by itself
		if vim.b[ev.buf].distky_last_position or vim.api.nvim_win_get_buf(0) ~= ev.buf then
			return
		end
		vim.b[ev.buf].distky_last_position = true
		local filetype = vim.filetype.match({ buf = ev.buf }) or vim.bo[ev.buf].filetype
		if filetype == "gitcommit" or filetype == "gitrebase" then
			return -- same file name, another text every time
		end
		local mark = vim.api.nvim_buf_get_mark(ev.buf, '"')
		if mark[1] > 0 and mark[1] <= vim.api.nvim_buf_line_count(ev.buf) then
			vim.api.nvim_win_set_cursor(0, mark)
		end
	end,
})

vim.api.nvim_create_autocmd("VimResized", {
	group = group,
	desc = "Share the new size among the splits of every tab",
	callback = function()
		for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
			vim.api.nvim_win_call(vim.api.nvim_tabpage_get_win(tab), function()
				vim.cmd("wincmd =")
			end)
		end
	end,
})

vim.api.nvim_create_autocmd("BufWritePre", {
	group = group,
	desc = "Create the missing folders of a file being saved",
	callback = function(ev)
		-- oil://, term:// and http:// are not paths, and special buffers write themselves
		if vim.bo[ev.buf].buftype ~= "" or ev.match:find("^%a[%w+.-]+://") then
			return
		end
		-- if it fails, the write that follows says why
		pcall(vim.fn.mkdir, vim.fs.dirname(ev.match), "p")
	end,
})
