-- The debugging owner: nvim-dap, its UI and the only debug keymaps. What can be
-- debugged comes from the language packs' debuggers.
local function dap(fn, ...)
	local args = { ... }
	return function()
		require("dap")[fn](unpack(args))
	end
end

-- Actions on the focused program, when several are debugged at once.
local function sessions(fn, ...)
	local args = { ... }
	return function()
		local result = require("distky.debug_sessions")[fn](unpack(args))
		if type(result) == "function" then
			result()
		end
	end
end

return {
	"mfussenegger/nvim-dap",
	dependencies = {
		{
			"igorlfs/nvim-dap-view",
			opts = {
				auto_toggle = "open", -- stays open after a crash, so its output can be read
				winbar = {
					sections = { "scopes", "watches", "breakpoints", "threads", "exceptions", "repl", "console" },
					default_section = "scopes",
					-- which program the panel is showing; a click switches
					controls = {
						enabled = true,
						buttons = { "program" },
						custom_buttons = {
							program = {
								render = function()
									return require("distky.debug_sessions").panel_title()
								end,
								action = sessions("pick"),
							},
						},
					},
				},
			},
		},
	},
	keys = {
		{ "<leader>bb", dap("toggle_breakpoint"), desc = "Toggle breakpoint" },
		{
			"<leader>bB",
			function()
				vim.ui.input({ prompt = "Stop when: " }, function(condition)
					if condition and condition ~= "" then
						require("dap").set_breakpoint(condition)
					end
				end)
			end,
			desc = "Conditional breakpoint",
		},
		{ "<leader>bx", dap("clear_breakpoints"), desc = "Clear all breakpoints" },
		{ "<leader>bc", sessions("continue"), desc = "Debug: start or continue" },
		{ "<leader>br", sessions("start"), desc = "Debug: run another program" },
		{ "<leader>bs", sessions("pick"), desc = "Debug: switch session" },
		{ "<leader>bl", dap("run_last"), desc = "Debug: run last again" },
		{ "<leader>bn", sessions("on_paused", "step_over"), desc = "Debug: next line (step over)" },
		{ "<leader>bi", sessions("on_paused", "step_into"), desc = "Debug: step into" },
		{ "<leader>bo", sessions("on_paused", "step_out"), desc = "Debug: step out" },
		{ "<leader>bh", sessions("on_paused", "run_to_cursor"), desc = "Debug: run to here" },
		{ "<leader>bq", sessions("quit"), desc = "Debug: quit one program" },
		{ "<leader>bQ", sessions("quit_all"), desc = "Debug: quit all programs" },
		{
			"<leader>bk",
			function()
				require("dap.ui.widgets").hover()
			end,
			mode = { "n", "x" },
			desc = "Debug: show value under cursor",
		},
		{ "<leader>bv", sessions("panel"), desc = "Debug: open panel and go there, or close it" },
	},
	config = function()
		local dap_module = require("dap")
		local debuggers = require("distky.languages").debuggers

		require("distky.debug_sessions").setup()

		local servers = {} -- configuration type -> the language server its sessions need
		for _, debugger in pairs(debuggers) do
			for type, adapter in pairs(debugger.adapters) do
				dap_module.adapters[type] = adapter
				servers[type] = debugger.server
			end
		end
		dap_module.providers.configs["distky.languages"] = function(bufnr)
			local debugger = debuggers[vim.bo[bufnr].filetype]
			return debugger and debugger.configurations(bufnr) or {}
		end

		-- A session outlives its buffers being hidden, so its server must too.
		require("distky.lsp_idle").hold(function(client)
			for _, session in pairs(dap_module.sessions()) do
				if servers[session.config.type] == client.name then
					return true
				end
			end
			return false
		end)

		-- The debug panels turn wrapping off, which cuts off long log lines.
		local panels = { ["dap-view"] = true, ["dap-view-term"] = true, ["dap-repl"] = true, ["dap-float"] = true }
		vim.api.nvim_create_autocmd({ "FileType", "BufWinEnter" }, {
			group = vim.api.nvim_create_augroup("distky_debug_wrap", { clear = true }),
			callback = vim.schedule_wrap(function(ev)
				if vim.api.nvim_buf_is_valid(ev.buf) and panels[vim.bo[ev.buf].filetype] then
					for _, win in ipairs(vim.fn.win_findbuf(ev.buf)) do
						vim.wo[win][0].wrap = vim.go.wrap
					end
				end
			end),
		})

		for name, sign in pairs({
			DapBreakpoint = { "●", "DiagnosticError" },
			DapBreakpointCondition = { "◆", "DiagnosticError" },
			DapBreakpointRejected = { "○", "DiagnosticHint" },
			DapStopped = { "▶", "DiagnosticWarn", "Visual" },
		}) do
			vim.fn.sign_define(name, { text = sign[1], texthl = sign[2], linehl = sign[3] or "" })
		end
	end,
}
