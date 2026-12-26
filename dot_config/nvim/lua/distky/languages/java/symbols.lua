-- Pickers for what the Spring Boot language server indexes: the endpoints and
-- the beans of every project in the workspace.
local container = require("distky.container")
local jdtls = require("distky.languages.java.jdtls")
local servers = require("distky.container.server")

local M = {}

-- "@/users/{id} -- GET - Accept: text/plain" -> { "GET", "/users/{id}", "Accept: text/plain" }
function M.parse_endpoint(name)
	local path, rest = name:match("^@(.-) %-%- (.*)$")
	path, rest = path or name:sub(2), rest or ""
	local methods = rest:match("^[%u,]+%f[^%w,]") or rest:match("^[%u,]+$")
	local extra = rest:sub(#(methods or "") + 1):gsub("^[%s-]+", "")
	return { methods or "ANY", path, extra }
end

-- "@+ 'clock' (@Bean) Clock" -> { "clock", "Clock", "@Bean" }
function M.parse_bean(name)
	local bean, rest = name:match("^@%+ '(.-)'%s*(.*)$")
	if not bean then
		return { name, "", "" }
	end
	local annotations = rest:match("^%b()")
	local type = vim.trim(rest:sub(#(annotations or "") + 1))
	return { bean, type, annotations and annotations:match("@[%w_.]+") or "" }
end

local KINDS = {
	endpoints = { title = "Endpoints", query = "@/", parse = M.parse_endpoint, sort = 2, widths = { 8, 50 } },
	beans = { title = "Beans", query = "@+", parse = M.parse_bean, sort = 1, widths = { 35, 40 } },
}

local function notify(message, level)
	vim.notify(message, level or vim.log.levels.INFO, { title = "Spring Boot" })
end

-- The workspace/symbol answer as sorted picker rows. The server matches loosely,
-- so an endpoint query can also return other symbols. Rows name their project when
-- there are several: joined folders or the modules of one build.
function M.rows(kind, symbols, ws)
	local spec, rows, projects = KINDS[kind], {}, {}
	for _, symbol in ipairs(symbols) do
		if vim.startswith(symbol.name, spec.query) then
			local start = symbol.location.range.start
			local filename = vim.uri_to_fname(symbol.location.uri)
			local project = vim.fs.basename(container.project_dir(ws, filename))
			projects[project] = true
			table.insert(rows, {
				columns = spec.parse(symbol.name),
				project = project,
				filename = filename,
				lnum = start.line + 1,
				col = start.character + 1,
			})
		end
	end
	table.sort(rows, function(a, b)
		local x, y = a.columns[spec.sort], b.columns[spec.sort]
		if x == y then
			return table.concat(a.columns, " ") .. a.project < table.concat(b.columns, " ") .. b.project
		end
		return x < y
	end)
	if vim.tbl_count(projects) < 2 then
		for _, row in ipairs(rows) do
			row.project = nil
		end
	end
	return rows
end

local function show(kind, rows)
	local spec = KINDS[kind]
	local conf = require("telescope.config").values
	local widths = vim.list_slice(spec.widths)
	if rows[1].project then
		local longest = 0
		for _, row in ipairs(rows) do
			longest = math.max(longest, vim.fn.strdisplaywidth(row.project))
		end
		table.insert(widths, 1, math.min(longest, 25))
	end
	local items = vim.tbl_map(function(width)
		return { width = width }
	end, widths)
	table.insert(items, { remaining = true })
	local displayer = require("telescope.pickers.entry_display").create({ separator = "  ", items = items })
	require("telescope.pickers")
		.new({}, {
			prompt_title = spec.title,
			finder = require("telescope.finders").new_table({
				results = rows,
				entry_maker = function(row)
					local place = vim.fs.basename(row.filename) .. ":" .. row.lnum
					local note = row.columns[3] ~= "" and row.columns[3] .. "  " or ""
					return {
						value = row,
						ordinal = table.concat({ row.project or "", table.concat(row.columns, " "), place }, " "),
						display = function()
							local cells = {
								{ row.columns[1], "TelescopeResultsIdentifier" },
								row.columns[2],
								{ note .. place, "TelescopeResultsComment" },
							}
							if row.project then
								table.insert(cells, 1, { row.project, "TelescopeResultsConstant" })
							end
							return displayer(cells)
						end,
						filename = row.filename,
						lnum = row.lnum,
						col = row.col,
					}
				end,
			}),
			sorter = conf.generic_sorter({}),
			previewer = conf.grep_previewer({}),
		})
		:find()
end

-- Pick one of the workspace's "endpoints" or "beans" and go there.
function M.find(kind)
	local bufnr = vim.api.nvim_get_current_buf()
	local path = vim.api.nvim_buf_get_name(bufnr)
	local ws = vim.startswith(path, "/") and container.workspace(path) or select(2, jdtls.find(bufnr))
	local spring = ws and servers.client(ws, "spring-boot")
	if not spring then
		return notify("No Spring Boot project here, or jdtls is still importing it", vim.log.levels.WARN)
	end
	spring:request("workspace/symbol", { query = KINDS[kind].query }, function(err, symbols)
		if err then
			return notify(err.message, vim.log.levels.ERROR)
		end
		local rows = M.rows(kind, symbols or {}, ws)
		if #rows == 0 then
			return notify("No " .. kind .. " found; the project may still be indexing")
		end
		show(kind, rows)
	end)
end

-- For the servers' on_attach: the keys work in a file as soon as one attaches.
function M.set_keymaps(_, bufnr)
	vim.keymap.set("n", "<leader>fe", function()
		M.find("endpoints")
	end, { buffer = bufnr, desc = "Find Spring endpoint" })
	vim.keymap.set("n", "<leader>fb", function()
		M.find("beans")
	end, { buffer = bufnr, desc = "Find Spring bean" })
end

return M
