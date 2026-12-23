local history = require("history")
local settings = require("session-settings")
require("worktree")

rex.action({
	name = "last_session",
	title = "Toggle Recent Session",
	category = "Session",
	run = function(ctx)
		if not ctx.client_id or not ctx.session_id then
			error("A Rex client and current session are required", 0)
		end
		local result, err = rex.call("session.list")
		if not result then
			error(err, 0)
		end
		local live = {}
		for _, session in ipairs(result.sessions or {}) do
			live[session.session_id] = true
		end
		local previous = history.previous(history.read(history.path()), ctx.client_id, ctx.session_id, live)
		if not previous then
			error("No recent session recorded; visit another session first", 0)
		end
		rex.client.queue("session.select", { session_id = previous })
	end,
})

rex.action({
	name = "split_down_small",
	title = "Split Down (12 Rows)",
	category = "Pane",
	run = function(ctx)
		if not ctx.session_id or not ctx.block_id then
			error("A Rex session and focused block are required", 0)
		end
		local size, size_err = rex.call("com.superlogical.terminal.size", {
			session_id = ctx.session_id,
			block_id = ctx.block_id,
			args = {},
		})
		if not size then
			error(size_err, 0)
		end
		if not size.rows or size.rows < 2 then
			error("The focused terminal is too short to split", 0)
		end
		-- Allow one extra row for the new pane header.
		local ratio = 1 - math.min(13 / size.rows, 0.5)
		local result, err = rex.call("session.new_split", {
			session_id = ctx.session_id,
			anchor_id = ctx.block_id,
			direction = "vertical",
			side = "after",
			ratio = ratio,
			layout = { block = { flavor = "com.superlogical.terminal.shell" } },
			focus = true,
		})
		if not result then
			error(err, 0)
		end
		local resized, resize_err = rex.call("session.resize_pane", {
			session_id = ctx.session_id,
			direction = "vertical",
			before_block_id = ctx.block_id,
			after_block_id = result.block_ids[1],
			ratio = ratio,
		})
		if not resized then
			error(resize_err, 0)
		end
	end,
})

local function popup_layer(ctx, command)
	if not ctx.client_id or not ctx.session_id then
		error("A Rex client and current session are required", 0)
	end
	local result, err = rex.session.new_layer({
		bounds = { 0.1, 0.1, 0.8, 0.8 },
		focus = true,
		layout = {
			block = {
				flavor = "com.superlogical.terminal.shell",
				options = { shell = "none", command = command },
			},
		},
	})
	if not result then
		error(err, 0)
	end
	return result
end

rex.action({
	name = "pi_kimi_popup",
	title = "Open Floating Pi (Kimi K3)",
	category = "Pane",
	run = function(ctx)
		return popup_layer(ctx, { "pi", "--model", "github-copilot/claude-haiku-5.5" })
	end,
})

rex.action({
	name = "show_shortcuts",
	title = "Show Configured Shortcuts",
	category = "Keys",
	run = function(ctx)
		return popup_layer(ctx, { settings.shortcuts_popup })
	end,
})

rex.action({
	name = "close_pr_session",
	title = "Close PR / Worktree Session",
	category = "Session",
	run = function(ctx)
		if not ctx.client_id or not ctx.session_id then
			error("A Rex client and current session are required", 0)
		end
		local result, err = rex.call("session.list")
		if not result then
			error(err, 0)
		end
		for _, session in ipairs(result.sessions or {}) do
			if session.session_id == ctx.session_id then
				if not session.label:match("^.+ #%d+$") and not session.label:match("^.+: .+$") then
					error("Not a PR / worktree session: " .. session.label, 0)
				end
				local destroyed, destroy_err = rex.call("session.destroy", { session_id = ctx.session_id })
				if not destroyed then
					error(destroy_err, 0)
				end
				return destroyed
			end
		end
		error("Current session was not found", 0)
	end,
})

local HOME = os.getenv("HOME") or ""

local function exec_env()
	-- The server's PATH may not include the nix profile.
	return { PATH = HOME .. "/.nix-profile/bin:" .. (os.getenv("PATH") or "/usr/bin:/bin") }
end

local function open_session()
	local r, err = rex.exec({ "zoxide", "query", "--list" }, { env = exec_env() })
	if not (r and r.ok) then
		rex.log("warn", "open_session: zoxide failed: " .. tostring(r and r.stderr or err))
		return
	end

	local items = {}
	for dir in r.stdout:gmatch("[^\n]+") do
		-- rex.ui.pick takes at most 2,000 items; zoxide lists the best first.
		if #items == 2000 then
			break
		end
		local pretty = dir
		if dir:sub(1, #HOME + 1) == HOME .. "/" then
			pretty = "~" .. dir:sub(#HOME + 1)
		end
		items[#items + 1] = { id = dir, title = dir:match("[^/]+$") or dir, subtitle = pretty, icon = "folder" }
	end

	local dir = rex.ui.pick({ title = "Open session", placeholder = "Filter directories", items = items })
	if dir == nil then
		return
	end
	local label = rex.ui.input({ title = "Session name", value = dir:match("[^/]+$") or dir, confirm = "Open session" })
	if label == nil then
		return
	end

	local session = assert(rex.call("session.create", {
		label = label,
		initial_windows = {
			{ layout = { block = { flavor = "com.superlogical.terminal.shell", options = { cwd = dir } } } },
		},
	}))
	rex.client.queue("session.select", { session_id = session.session_id })
end

rex.action({
	name = "open_session",
	title = "Open Directory as Session…",
	description = "Pick a directory zoxide knows, then start a named session there.",
	category = "Session",
	keywords = "new session project directory zoxide",
	run = open_session,
})

local function parse_clone_input(raw)
	local tokens = {}
	for token in (raw or ""):gmatch("%S+") do
		tokens[#tokens + 1] = token
	end
	local spec = tokens[1]
	if not spec then
		return nil
	end

	local url, default_name
	if spec:match("^https?://") or spec:match("^git@") then
		url = spec
		local clean = spec:gsub("/+$", "")
		default_name = (clean:match("([^/:]+)$") or clean):gsub("%.git$", "")
	else
		local slug = spec:find("/", 1, true) and spec or ("cultureamp/" .. spec)
		slug = slug:gsub("/+$", "")
		url = "https://github.com/" .. slug
		default_name = (slug:match("[^/]+$") or slug):gsub("%.git$", "")
	end

	local repo_name = tokens[2] or default_name
	if not repo_name or repo_name == "" or repo_name == "." or repo_name == ".." then
		return nil
	end
	return url, repo_name
end

local CLONE_FISH_SCRIPT = table.concat({
	"mkdir -p -- (path dirname -- $argv[2])",
	"&& git clone -- $argv[1] $argv[2]",
	"&& cd -- $argv[2];",
	"if command -q zoxide; and test -d $argv[2]; zoxide add -- $argv[2]; end;",
	"exec fish -l",
}, " ")

local REFRESH_REPOS_SCRIPT = table.concat({
	'mkdir -p -- "$(dirname -- "$1")"',
	'&& tmp="$1.tmp.$$"',
	'&& if gh repo list cultureamp --no-archived --limit 2000 --json name,nameWithOwner,description > "$tmp" && [ -s "$tmp" ];',
	'then mv -f -- "$tmp" "$1";',
	'else rm -f -- "$tmp"; exit 1; fi',
}, " ")

local function repo_cache_path()
	local cache = os.getenv("XDG_CACHE_HOME")
	if not cache or cache == "" then
		cache = HOME .. "/.cache"
	end
	return cache .. "/rex/cultureamp-repos.json"
end

local function read_repo_cache(path)
	local file = io.open(path, "r")
	if not file then
		return nil
	end
	local data = file:read("*a")
	file:close()
	if not data or data == "" then
		return nil
	end
	local ok, decoded = pcall(rex.json.decode, data)
	if not ok or type(decoded) ~= "table" then
		return nil
	end
	return decoded
end

local function build_repo_items(repos)
	local items = {}
	if type(repos) ~= "table" then
		return items
	end
	for _, repo in ipairs(repos) do
		if #items == 2000 then
			break
		end
		if type(repo) == "table" and type(repo.nameWithOwner) == "string" and repo.nameWithOwner ~= "" then
			local title = (type(repo.name) == "string" and repo.name ~= "") and repo.name or repo.nameWithOwner
			local subtitle = (type(repo.description) == "string" and repo.description ~= "")
				and repo.description
				or repo.nameWithOwner
			items[#items + 1] = {
				id = repo.nameWithOwner,
				title = title,
				subtitle = subtitle,
				icon = "code",
			}
		end
	end
	return items
end

local function load_cultureamp_repos(path)
	local cached = read_repo_cache(path)
	if cached then
		return build_repo_items(cached), false
	end

	local r, err = rex.exec({ "sh", "-c", REFRESH_REPOS_SCRIPT, "_", path }, { env = exec_env() })
	if not (r and r.ok) then
		rex.log("warn", "clone_repo: gh repo list failed: " .. tostring(r and r.stderr or err))
		return {}, false
	end

	return build_repo_items(read_repo_cache(path)), true
end

local function refresh_cultureamp_repos_async(path)
	rex.exec.start({ "sh", "-c", REFRESH_REPOS_SCRIPT, "_", path }, {
		env = exec_env(),
		detach = true,
	})
end

local function clone_repo()
	local cache_path = repo_cache_path()
	local items, just_fetched = load_cultureamp_repos(cache_path)

	local choice = rex.ui.pick({
		title = "Clone GitHub repo",
		placeholder = "Filter cultureamp repos, or type [org/]repo [dir]",
		confirm = "Clone",
		items = items,
		allow_other = true,
	})
	if choice == nil then
		return
	end

	local raw = type(choice) == "table" and choice.text or choice
	local url, repo_name = parse_clone_input(raw)
	if not url then
		return
	end

	if not just_fetched then
		refresh_cultureamp_repos_async(cache_path)
	end

	local dev_path = HOME .. "/dev/" .. repo_name
	local label = repo_name:match("[^/]+$") or repo_name
	local exists = rex.exec({ "test", "-d", dev_path })

	local options
	if exists and exists.ok then
		options = { cwd = dev_path }
	else
		options = {
			cwd = HOME,
			command = { "fish", "-c", CLONE_FISH_SCRIPT, "--", url, dev_path },
		}
	end

	local session = assert(rex.call("session.create", {
		label = label,
		initial_windows = {
			{ layout = { block = { flavor = "com.superlogical.terminal.shell", options = options } } },
		},
	}))
	rex.client.queue("session.select", { session_id = session.session_id })
end

rex.action({
	name = "clone_repo",
	title = "Clone GitHub Repo…",
	description = "Clone a GitHub repository into ~/dev and open it in a new session.",
	category = "Session",
	keywords = "clone github repo git new session",
	run = clone_repo,
})

local function bind(key, action, args)
	rex.bind("cmd+shift+" .. key, action, args)
end

for key, direction in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
	bind(key, "pane.focus", { direction = direction })
	bind("ctrl+" .. key, "pane.resize", { direction = direction, amount = 5 })
end

rex.bind("alt+u", "pane.split", { direction = "down" })
rex.bind("alt+i", "split_down_small")
rex.bind("alt+o", "pane.split", { direction = "right" })
bind("z", "pane.zoom")
bind("x", "pane.close")

rex.bind("ctrl+tab", "client.navigate.back")
rex.bind("ctrl+shift+tab", "client.navigate.forward")
rex.bind("cmd+k", "pane.go_to")
rex.bind("cmd+[Period]", "pane.view_activity")
rex.bind("cmd+w", "pane.close")
rex.bind("cmd+shift+f", "pi_kimi_popup")
rex.bind("alt+shift+[Slash]", "show_shortcuts")

bind("c", "client.tab.new")
bind("n", "client.tab.next")
bind(",", "client.tab.rename")
for index = 1, 9 do
	bind(tostring(index), "client.tab.goto", { index = index })
end

bind("s", "session.switch")
bind("g", "clone_repo")
rex.bind("cmd+o", "open_session")
rex.bind("alt+shift+p", "worktree_picker")
rex.bind("alt+shift+o", "worktree_picker_repo")
bind("a", "last_session")
bind("[BracketRight]", "session.next")
bind("[BracketLeft]", "session.previous")
bind("ctrl+n", "session.new")
rex.bind("cmd+r", "client.tab.rename")
rex.bind("alt+shift+ctrl+w", "close_pr_session")
bind("r", "client.config.reload")
