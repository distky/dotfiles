-- Whether a web project's own code may run on this machine. Linters, formatters
-- and the Svelte and Tailwind servers run the project's node_modules and config
-- files, so opening a cloned repo would run whatever it contains. Neovim asks
-- once per project and remembers the answer (:help trust); :WebTrust asks again.
--
--   root(path)     the project the answer is about
--   answer(path)   true, false, or nil while the question is open
--   trusted(path)  whether the answer is yes
--   has_code(path) whether a formatter could find anything of the project to run
--   gate(bufnr, server_root) -> true, false (its own tools only) or nil (don't start)
--
-- The question never blocks: until it is answered nothing starts, and then the
-- project's open files get their servers. It waits for a session to finish loading
-- and needs more than one key, so typing ahead can't answer it unseen.
local M = {}

local answers = {} -- project root -> boolean, for this Neovim
local waiting = {} -- buffer -> true when a server's own root is what has no answer
local queue = {} -- project roots to ask about, the first one being asked

local function dir_of(path)
	path = vim.fs.normalize(vim.fs.abspath(path))
	return vim.fn.isdirectory(path) == 1 and path or vim.fs.dirname(path)
end

-- The git repository; outside one, the topmost folder with a package.json or
-- node_modules, because tools look in all of them. Never the home folder that way.
function M.root(path)
	local dir = dir_of(path)
	local git = vim.fs.root(dir, ".git")
	if git then
		return git
	end
	local home, top = vim.fs.normalize(assert(vim.uv.os_homedir())), dir
	local d = dir
	while d ~= home and d ~= vim.fs.dirname(d) do
		if vim.uv.fs_stat(d .. "/package.json") or vim.uv.fs_stat(d .. "/node_modules") then
			top = d
		end
		d = vim.fs.dirname(d)
	end
	return top
end

-- The recorded answer, or nil. vim.secure can only be asked together with its own
-- prompt, which one key answers, so that prompt is made to say "ignore".
local function recorded(root)
	local confirm, unknown = vim.fn.confirm, false
	---@diagnostic disable-next-line: duplicate-set-field -- put back below
	vim.fn.confirm = function()
		unknown = true
		return 1
	end
	local ok, allowed = pcall(vim.secure.read, root)
	vim.fn.confirm = confirm
	if not ok or unknown then
		return nil
	end
	return allowed == true
end

-- Give open files the servers that were waiting for the answer about `root`.
local function attach(root)
	local others = waiting
	waiting = {}
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		local name = vim.api.nvim_buf_get_name(buf)
		if vim.api.nvim_buf_is_loaded(buf) and vim.startswith(name, "/") and (others[buf] or M.root(name) == root) then
			require("distky.lsp.idle").reattach(buf)
		end
	end
end

local CHOICES = {
	{ text = "Not now", trusted = false },
	{ text = "Yes, always", trusted = true, action = "allow" },
	{ text = "No, never", trusted = false, action = "deny" },
}

-- The picker cuts a long title at its end, where the project's name is.
local function shorten(root)
	local path = vim.fn.fnamemodify(root, ":~")
	local length = vim.fn.strchars(path)
	return length > 50 and "…" .. vim.fn.strcharpart(path, length - 49) or path
end

local function ask_next()
	local root = queue[1]
	if not root then
		return
	end
	while vim.fn.getchar(0) ~= 0 do -- typed before the question was there
	end
	vim.ui.select(CHOICES, {
		prompt = "Run code from " .. shorten(root) .. "?",
		format_item = function(choice)
			return choice.text
		end,
	}, function(choice)
		choice = choice or CHOICES[1]
		if choice.action then
			vim.secure.trust({ action = choice.action, path = root })
		end
		answers[root] = choice.trusted
		table.remove(queue, 1)
		vim.schedule(function()
			attach(root)
			ask_next()
		end)
	end)
end

-- Ask once Neovim has started and no session is loading.
local function ask_when_ready()
	local event = vim.v.vim_did_enter == 0 and "VimEnter" or vim.g.SessionLoad == 1 and "SessionLoadPost"
	if event then
		vim.api.nvim_create_autocmd(event, { once = true, callback = vim.schedule_wrap(ask_when_ready) })
	else
		ask_next()
	end
end

local function ask(root)
	if vim.list_contains(queue, root) then
		return
	end
	table.insert(queue, root)
	if #queue == 1 then
		vim.schedule(ask_when_ready)
	end
end

function M.answer(path)
	if require("distky.scratch").owns(path) then
		return false -- your own notes, with nothing of a project to run
	end
	local root = M.root(path)
	if answers[root] == nil then
		answers[root] = recorded(root)
	end
	if answers[root] == nil then
		if #vim.api.nvim_list_uis() == 0 then
			return false -- nobody to ask
		end
		ask(root)
	end
	return answers[root]
end

function M.trusted(path)
	return M.answer(path) == true
end

-- Files that can make a formatter run code, by themselves or by naming a plugin.
local CODE = {
	"^node_modules$",
	"^package%.json5?$",
	"^package%.yaml$",
	"^bunfig%.toml$",
	"^%.pnp%.",
	"^%.prettierrc",
	"^%.oxfmtrc",
	"%.config%.[cm]?[jt]s$",
}

function M.has_code(path)
	local dir = dir_of(path)
	while true do
		for name in vim.fs.dir(dir) do
			for _, pattern in ipairs(CODE) do
				if name:find(pattern) then
					return true
				end
			end
		end
		local parent = vim.fs.dirname(dir)
		if parent == dir then
			return false
		end
		dir = parent
	end
end

-- A server's root can lie outside the file's project (a lockfile further up, or
-- the current directory). One server has one level of trust, so it doesn't start
-- for a file whose project has another.
function M.gate(bufnr, server_root)
	local file = M.answer(vim.api.nvim_buf_get_name(bufnr))
	if file == nil then
		return nil
	end
	local server = M.answer(server_root)
	if server == nil then
		waiting[bufnr] = true
	end
	if file == server then
		return file
	end
end

vim.api.nvim_create_user_command("WebTrust", function()
	local name = vim.api.nvim_buf_get_name(0)
	local root = M.root(vim.startswith(name, "/") and name or vim.uv.cwd())
	vim.secure.trust({ action = "remove", path = root })
	answers[root] = nil
	M.answer(root)
	vim.notify("Servers already running change with <leader>rs", vim.log.levels.INFO, { title = "Web trust" })
end, { desc = "Ask again whether this project's own code may run" })

return M
