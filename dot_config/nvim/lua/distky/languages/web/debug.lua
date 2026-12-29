-- Debugging JavaScript and TypeScript. Node and the browser go through
-- vscode-js-debug. Bun speaks WebKit's inspector protocol, which js-debug can't
-- use, so Bun goes through its own debug adapter (see nvim/bun-debug/bridge.ts).
local runtime = require("distky.languages.web.runtime")

local NODE_PORT = 9229
local SKIP = { "<node_internals>/**", "**/node_modules/**" }

local BROWSERS = {
	"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
	"/Applications/Brave Browser.app/Contents/MacOS/Brave Browser",
	"/Applications/Chromium.app/Contents/MacOS/Chromium",
	"google-chrome",
	"brave-browser",
	"chromium",
	"chromium-browser",
}

local function browser()
	for _, candidate in ipairs(BROWSERS) do
		if vim.fn.executable(candidate) == 1 then
			return vim.fn.exepath(candidate)
		end
	end
end

local js_debug = {
	type = "server",
	host = "127.0.0.1",
	port = "${port}",
	executable = {
		command = vim.fs.joinpath(vim.fn.stdpath("data"), "mason/bin/js-debug-adapter"),
		args = { "${port}", "127.0.0.1" },
	},
}

-- Programs print no colors when their output isn't a terminal, unless told to.
-- Bun's adapter does this by itself. js-debug also needs outputCapture = "std" to
-- pass on what a terminal would show: by default it takes only console.log and the
-- like, without the colors of objects, and drops writes to process.stdout.
local COLOR = not vim.env.NO_COLOR and { FORCE_COLOR = "1" } or nil

local BUN_DEBUG = vim.fs.joinpath(vim.fn.stdpath("config"), "bun-debug")
local bun = {
	type = "executable",
	command = "bun",
	args = { vim.fs.joinpath(BUN_DEBUG, "adapter.js") },
	-- not the project: bun would load its .env here and pass it on to the program
	options = { cwd = BUN_DEBUG },
}

local function bun_launch(name, command, dir)
	return {
		type = "bun",
		request = "launch",
		name = "Bun: " .. name,
		runtime = "sh",
		runtimeArgs = { "-c", command },
		__skipValidation = true, -- there is no `program`, the command has it
		cwd = dir,
	}
end

-- A field nvim-dap asks for when the entry is chosen.
local function ask(prompt, default)
	return function()
		local co = coroutine.running()
		vim.ui.input({ prompt = prompt, default = default and default() }, function(answer)
			vim.schedule(function()
				coroutine.resume(co, answer)
			end)
		end)
		local answer = coroutine.yield()
		return answer and answer ~= "" and vim.trim(answer) or require("dap").ABORT
	end
end

local last_url = {} -- package folder -> the page last debugged

local M = {
	adapters = { ["pwa-node"] = js_debug, ["pwa-chrome"] = js_debug, bun = bun },
}

function M.configurations(bufnr)
	local path = vim.api.nvim_buf_get_name(bufnr)
	local dir = vim.fs.root(path, "package.json") or vim.fs.dirname(path)
	local package = " · " .. vim.fs.basename(dir) -- tells two apps' "dev" apart
	local configs = {}

	if browser() then
		table.insert(configs, {
			type = "pwa-chrome",
			request = "launch",
			name = "Browser: a running dev server",
			url = function()
				local url = ask("Page: ", function()
					return last_url[dir] or "http://localhost:5173"
				end)()
				if type(url) == "string" then
					last_url[dir] = url
				end
				return url
			end,
			webRoot = dir,
			-- its own empty profile, not the one you browse with
			runtimeExecutable = browser(),
			skipFiles = SKIP,
		})
	end

	local runner = runtime.runner(dir)
	for _, script in ipairs(runtime.scripts(dir)) do
		if script.runtime == "node" then
			table.insert(configs, {
				type = "pwa-node",
				request = "launch",
				name = "Node: " .. script.name .. package,
				runtimeExecutable = runner,
				runtimeArgs = { "run", script.name },
				cwd = dir,
				env = COLOR,
				outputCapture = "std",
				console = "internalConsole",
				skipFiles = SKIP,
			})
		else
			local command = runtime.exec(script.command)
			if command then
				table.insert(configs, bun_launch(script.name .. package, command, dir))
			end
		end
	end

	local uses_bun = runner == "bun"
	local file = vim.fs.basename(path)
	if uses_bun and file:match("[._]test%.[cm]?[jt]sx?$") or uses_bun and file:match("[._]spec%.[cm]?[jt]sx?$") then
		-- time spent paused counts towards bun's limit of 5 seconds per test
		local command = "exec bun test --timeout 3600000 " .. vim.fn.shellescape(path)
		table.insert(configs, bun_launch("this test file, " .. file, command, dir))
	elseif uses_bun and path:match("%.[cm]?[jt]sx?$") then
		table.insert(configs, bun_launch("this file, " .. file, "exec bun " .. vim.fn.shellescape(path), dir))
	end
	if path:match("%.[cm]?[jt]s$") then
		table.insert(configs, {
			type = "pwa-node",
			request = "launch",
			name = "Node: this file, " .. file,
			program = path,
			cwd = dir,
			env = COLOR,
			outputCapture = "std",
			console = "internalConsole",
			skipFiles = SKIP,
		})
	end
	table.insert(configs, {
		type = "pwa-node",
		request = "attach",
		name = "Node: attach to port " .. NODE_PORT,
		port = NODE_PORT,
		cwd = dir,
		skipFiles = SKIP,
	})
	if uses_bun then
		table.insert(configs, {
			type = "bun",
			request = "attach",
			name = "Bun: attach (started with bun --inspect)",
			url = ask("The ws:// address bun printed: "),
		})
	end
	return configs
end

return M
