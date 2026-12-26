-- One notification that follows jdtls from start to ready. The first import of
-- a project downloads its libraries, which takes minutes and otherwise looks
-- like nothing is happening.
local M = {}

local INTERVAL_MS = 250
local importing = {} -- client id -> what to do if it stops

local function show(client, message, opts)
	vim.notify(message, opts.level or vim.log.levels.INFO, {
		id = "jdtls_" .. client.id, -- replaces the previous one
		title = "Java: " .. vim.fs.basename(client.config.root_dir),
		timeout = opts.timeout, -- false: stays until replaced
	})
end

-- "Importing Maven project(s) - 1MB/3MB (40%) https://…/tomcat-11.jar" -> two short lines
function M.describe(value)
	local text = value.message or value.title or ""
	local file = text:match("https?://%S*/([^/%s]+)")
	text = text:gsub("%s+%-%s.*$", ""):gsub("https?://%S+", "")
	local percent = value.percentage and value.percentage > 0 and string.format(" (%d%%)", value.percentage) or ""
	return vim.trim(text) .. percent .. (file and "\ndownloading " .. file or "")
end

function M.on_init(client)
	local group = vim.api.nvim_create_augroup("distky_jdtls_progress_" .. client.id, { clear = true })
	local last = 0
	local function finish()
		importing[client.id] = nil
		pcall(vim.api.nvim_del_augroup_by_id, group)
	end

	show(client, "Starting", { timeout = false })
	vim.api.nvim_create_autocmd("LspProgress", {
		group = group,
		callback = function(ev)
			local value = ev.data.params.value
			local now = vim.uv.now()
			if ev.data.client_id ~= client.id or value.kind == "end" or now - last < INTERVAL_MS then
				return
			end
			last = now
			show(client, M.describe(value), { timeout = false })
		end,
	})
	client.handlers["language/status"] = function(_, status)
		if status.type == "ServiceReady" then
			finish()
			show(client, "Ready", { timeout = 3000 })
		elseif status.type == "Error" then
			finish()
			show(client, "Import failed: " .. status.message .. "\n:JdtShowLogs has details", {
				level = vim.log.levels.ERROR,
				timeout = 10000,
			})
		end
	end
	-- a server that dies before it is ready would leave the notification up
	importing[client.id] = function()
		finish()
		show(client, "Stopped before it was ready", { level = vim.log.levels.WARN, timeout = 5000 })
	end
end

function M.on_exit(client_id)
	if importing[client_id] then
		importing[client_id]()
	end
end

return M
