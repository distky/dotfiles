-- What tsc is told about a scratch buffer (lua/distky/languages/web/scratch_tsc.lua).
-- Run from the repo root:  nvim --headless -l tests/nvim/scratch_tsc.lua
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
vim.opt.rtp:prepend(repo .. "/dot_config/nvim")
package.path = repo .. "/dot_config/nvim/lua/?.lua;" .. repo .. "/dot_config/nvim/lua/?/init.lua;" .. package.path

local failures, passed = 0, 0
local function check(name, got, want)
	local ok = vim.deep_equal(got, want)
	passed, failures = passed + (ok and 1 or 0), failures + (ok and 0 or 1)
	print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "  got " .. vim.inspect(got)))
end

local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")
local scratch = require("distky.scratch")
scratch.dir = tmp .. "/scratch"
vim.fn.mkdir(scratch.dir, "p")
local file = scratch.dir .. "/ab12.typescript"
vim.fn.writefile({ vim.json.encode({ cwd = tmp }) }, file .. ".meta")

local sent, answer, handlers
local rpc = require("distky.languages.web.scratch_tsc").wrap(function(dispatchers)
	handlers = dispatchers
	return {
		notify = function(_, params)
			sent = params
		end,
		request = function(_, params, callback)
			sent = params
			callback(nil, answer)
		end,
	}
end, {
	notification = function(_, params)
		sent = params
	end,
})

local mine, theirs = vim.uri_from_fname(file), vim.uri_from_fname(tmp .. "/ab12.scratch.ts")
rpc.notify("textDocument/didOpen", { textDocument = { uri = mine, text = "x\n" } })
check("the server hears of a module in the folder", sent.textDocument, { uri = theirs, text = "x\n;export {}\n" })
rpc.notify("textDocument/didChange", { textDocument = { uri = mine }, contentChanges = { { text = "y\n" } } })
check("a whole new text stays a module", sent.contentChanges[1].text, "y\n;export {}\n")

local got
answer = { { uri = theirs }, changes = { [theirs] = 1 } }
rpc.request("textDocument/definition", { textDocument = { uri = mine } }, function(_, result)
	got = result
end)
check("requests name it the same way", sent.textDocument.uri, theirs)
check("answers name the buffer again", got, { { uri = mine }, changes = { [mine] = 1 } })
handlers.notification("textDocument/publishDiagnostics", { uri = theirs })
check("so do notifications", sent.uri, mine)

local buf = vim.uri_to_bufnr(mine)
vim.fn.bufload(buf)
local function edit(line)
	return { range = { start = { line = line, character = 0 } } }
end
answer = { edit(0), edit(1) }
rpc.request("textDocument/formatting", { textDocument = { uri = mine } }, function(_, result)
	got = result
end)
check("formatting leaves the added line out", got, { edit(0) })

local other = vim.uri_from_fname(tmp .. "/real.ts")
rpc.notify("textDocument/didOpen", { textDocument = { uri = other, text = "x\n" } })
check("other files go as they are", sent.textDocument, { uri = other, text = "x\n" })

-- Nothing is copied while no scratch buffer is open in the server.
local received, reply, respond
rpc = require("distky.languages.web.scratch_tsc").wrap(function(dispatchers)
	handlers = dispatchers
	return {
		notify = function(_, params)
			sent = params
		end,
		request = function(_, params, callback)
			sent, respond = params, callback
		end,
	}
end, {
	notification = function(_, params)
		received = params
	end,
	server_request = function(_, params)
		received = params
		return reply
	end,
})

local function untouched(name, uri)
	local params = { textDocument = { uri = uri }, contentChanges = { { text = "y\n" } } }
	rpc.notify("textDocument/didChange", params)
	check(name .. ": a notification out is the same table", rawequal(sent, params), true)
	rpc.request("textDocument/hover", params, function(_, result)
		got = result
	end)
	check(name .. ": so is a request", rawequal(sent, params), true)
	local result = { uri = uri }
	respond(nil, result)
	check(name .. ": and its answer", rawequal(got, result), true)
	handlers.notification("textDocument/publishDiagnostics", result)
	check(name .. ": and a notification in", rawequal(received, result), true)
	reply = {}
	local back = handlers.server_request("workspace/applyEdit", result)
	check(name .. ": and the server's requests", { rawequal(received, result), rawequal(back, reply) }, { true, true })
end

untouched("no scratch buffer", other)

local second = scratch.dir .. "/cd34.javascript"
vim.fn.writefile({ vim.json.encode({ cwd = tmp }) }, second .. ".meta")
local mine2, theirs2 = vim.uri_from_fname(second), vim.uri_from_fname(tmp .. "/cd34.scratch.js")
rpc.notify("textDocument/didOpen", { textDocument = { uri = mine, text = "x\n" } })
rpc.notify("textDocument/didOpen", { textDocument = { uri = mine2, text = "x\n" } })

local late
rpc.request("textDocument/definition", { textDocument = { uri = mine } }, function(_, result)
	late = result
end)
local answer_late = respond

rpc.notify("textDocument/didClose", { textDocument = { uri = mine } })
check("didClose still names the server's file", sent.textDocument.uri, theirs)
answer_late(nil, { uri = theirs })
check("an answer after the close names the buffer", late, { uri = mine })
handlers.notification("textDocument/publishDiagnostics", { uri = theirs })
check("the closed one is forgotten", received.uri, theirs)
rpc.notify("textDocument/didSave", { textDocument = { uri = mine } })
check("in both directions", sent.textDocument.uri, mine)
handlers.notification("textDocument/publishDiagnostics", { uri = theirs2 })
check("the other is still known", received.uri, mine2)

rpc.notify("textDocument/didClose", { textDocument = { uri = mine2 } })
untouched("all closed", other)
untouched("all closed, the old buffer", mine)

vim.fn.delete(tmp, "rf")
print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
