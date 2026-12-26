-- The Podman adapter: the only file that knows Podman's command line. Another
-- runtime (Apple container) means another file with these functions. Each
-- async one calls back with (ok, result or error text).
local M = {}

local CONFIG_LABEL = "distky.config"

local function podman(args, cb)
	local cmd = vim.list_extend({ "podman" }, args)
	local started, err = pcall(vim.system, cmd, { text = true }, function(out)
		vim.schedule(function()
			if out.code == 0 then
				cb(true, vim.trim(out.stdout or ""))
			else
				cb(false, vim.trim(out.stderr or ""), out.code)
			end
		end)
	end)
	if not started then
		cb(false, vim.fn.executable("podman") == 0 and "podman is not installed" or tostring(err))
	end
end

-- Calls back with (true, boolean), or (false, error) when Podman isn't reachable.
function M.image_exists(image, cb)
	podman({ "image", "exists", image }, function(ok, out, code)
		if code == 1 then -- missing; 125 is a real failure
			return cb(true, false)
		end
		cb(ok, ok or out)
	end)
end

function M.build(image, dir, cb)
	podman({ "build", "--tag", image, "--file", vim.fs.joinpath(dir, "Containerfile"), dir }, cb)
end

-- Calls back with (true, { running, config }) or (true, nil) when there is none.
function M.inspect(id, cb)
	podman({ "ps", "--all", "--filter", "name=^" .. id .. "$", "--format", "json" }, function(ok, out)
		if not ok then
			return cb(false, out)
		end
		local found = vim.json.decode(out)[1]
		cb(true, found and { running = found.State == "running", config = (found.Labels or {})[CONFIG_LABEL] })
	end)
end

-- Everything the panel shows about a running or stopped container, or nil.
function M.details(id, cb)
	podman({ "ps", "--all", "--filter", "name=^" .. id .. "$", "--format", "json" }, function(ok, out)
		local found = ok and vim.json.decode(out)[1]
		if not found then
			return cb(ok, not ok and out or nil)
		end
		local details = {
			running = found.State == "running",
			config = (found.Labels or {})[CONFIG_LABEL],
			image = found.Image,
			started = found.StartedAt,
			processes = {},
		}
		if not details.running then
			return cb(true, details)
		end
		podman({ "stats", "--no-stream", "--format", "json", id }, function(stats_ok, stats)
			local usage = stats_ok and vim.json.decode(stats)[1] or {}
			details.memory, details.cpu = usage.mem_usage, usage.cpu_percent
			podman({ "top", id, "etime", "rss", "args" }, function(top_ok, top)
				for line in vim.gsplit(top_ok and top or "", "\n") do
					local age, rss, args = line:match("^(%S+)%s+(%d+)%s+(.*)$")
					if age then
						table.insert(details.processes, {
							age = (age:gsub("%.%d+s$", "s")),
							memory_mb = math.floor(tonumber(rss) / 1024),
							args = args,
						})
					end
				end
				cb(true, details)
			end)
		end)
	end)
end

-- The whole security posture. Nothing from the host gets in except the
-- workspace's folders, mounted at their own paths so no path needs translating.
function M.run_args(spec)
	local args = {
		"run",
		"--detach",
		"--pull=never",
		"--name=" .. spec.id,
		"--label=" .. CONFIG_LABEL .. "=" .. spec.config,
		"--init", -- reaps processes and lets the container stop at once
		"--stop-timeout=5",
		-- the image's non-root user acts as you on the mounted folders
		"--userns=keep-id:uid=65532,gid=65532",
		"--cap-drop=ALL",
		"--security-opt=no-new-privileges",
		"--read-only",
		"--tmpfs=/tmp:rw,exec,nosuid,nodev,mode=1777",
		"--pids-limit=4096",
		"--memory=" .. spec.memory,
		-- Maven and Gradle caches; outlives the container
		"--volume=" .. spec.id .. ":/home/build",
	}
	-- SELinux hosts (Fedora) only let a container read relabelled folders.
	local relabel = spec.selinux and ",relabel=shared" or ""
	for _, folder in ipairs(spec.folders) do
		table.insert(args, string.format("--mount=type=bind,source=%s,target=%s%s", folder, folder, relabel))
	end
	if spec.offline then
		-- Only loopback is left. That is enough for what goes through `podman exec`
		-- (language servers, debugging), but no port can be published.
		vim.list_extend(args, { "--network=none", "--env=MAVEN_ARGS=--offline" })
	else
		for _, port in ipairs(spec.ports) do
			table.insert(args, "--publish=127.0.0.1:" .. port)
		end
	end
	table.insert(args, spec.image)
	return args
end

function M.create(spec, cb)
	podman(M.run_args(spec), cb)
end

function M.start(id, cb)
	podman({ "start", id }, cb)
end

function M.stop(id, cb)
	podman({ "stop", "--ignore", id }, cb)
end

-- Stop without waiting, for when Neovim is exiting.
function M.stop_detached(id)
	pcall(vim.system, { "podman", "stop", "--ignore", id }, { detach = true, stdout = false, stderr = false })
end

function M.remove(id, cb)
	podman({ "rm", "--force", "--ignore", id }, cb)
end

-- Delete the workspace's caches; its container must be gone.
function M.remove_volume(id, cb)
	podman({ "volume", "rm", "--force", id }, cb)
end

-- The host command that runs `argv` inside a running container.
function M.exec_argv(id, argv, opts)
	local cmd = { "podman", "exec", "--interactive" }
	if opts.tty then
		vim.list_extend(cmd, { "--tty", "--env=TERM=xterm-256color" })
	end
	vim.list_extend(cmd, { "--workdir=" .. opts.cwd, id })
	return vim.list_extend(cmd, argv)
end

return M
