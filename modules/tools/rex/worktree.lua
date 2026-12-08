local HOME = os.getenv("HOME") or ""

local function exec_env()
  return { PATH = HOME .. "/.nix-profile/bin:" .. (os.getenv("PATH") or "/usr/bin:/bin") }
end

local function trim(s)
  return (s or ""):match("^%s*(.-)%s*$")
end

local function run(argv, cwd)
  return rex.exec(argv, { cwd = cwd, env = exec_env() })
end

local function resolve_git_root(dir)
  local r = run({ "git", "-C", dir, "rev-parse", "--show-toplevel" })
  if r and r.ok then
    local root = trim(r.stdout)
    if root ~= "" then return root end
  end
  return nil
end

local function resolve_current_repo(ctx)
  if not ctx.block_id then return nil end
  local result = rex.block.call("com.superlogical.terminal", "process", { block_id = ctx.block_id })
  local process = result and (result.foreground or result.child)
  if process and process.cwd and process.cwd:sub(1, 1) == "/"
    and process.name ~= "ssh" and process.name ~= "mosh-client" then
    return resolve_git_root(process.cwd)
  end
  return nil
end

local function pick_repo()
  local dev = HOME .. "/dev"
  local r, err = run({ "zoxide", "query", "-l", "--base-dir", dev, "--exclude", dev })
  if not (r and r.ok) then
    rex.log("warn", "worktree_picker: zoxide failed: " .. tostring(r and r.stderr or err))
    return nil
  end
  local items = {}
  local prefix = dev .. "/"
  for dir in r.stdout:gmatch("[^\n]+") do
    if #items == 2000 then break end
    local title = dir
    if dir:sub(1, #prefix) == prefix then title = dir:sub(#prefix + 1) end
    local subtitle = dir
    if dir:sub(1, #HOME + 1) == HOME .. "/" then subtitle = "~" .. dir:sub(#HOME + 1) end
    items[#items + 1] = { id = dir, title = title, subtitle = subtitle, icon = "folder" }
  end
  if #items == 0 then return nil end
  local dir = rex.ui.pick({
    title = "Select repository",
    placeholder = "Filter repositories",
    items = items,
  })
  if dir == nil then return nil end
  return resolve_git_root(dir)
end

local function build_items(worktrees, prs)
  local sorted_prs = {}
  for _, pr in ipairs(prs or {}) do
    sorted_prs[#sorted_prs + 1] = pr
  end
  table.sort(sorted_prs, function(a, b)
    return (a.updatedAt or "") > (b.updatedAt or "")
  end)

  local pr_by_branch = {}
  for _, pr in ipairs(sorted_prs) do
    if pr.headRefName and not pr_by_branch[pr.headRefName] then
      pr_by_branch[pr.headRefName] = pr.number
    end
  end

  local items, meta, has_worktree = {}, {}, {}
  for _, item in ipairs((worktrees and worktrees.items) or {}) do
    if item.worktree and item.worktree.path then
      local branch = (item.branch or "detached"):gsub(":refs/pull/%d+/head$", "")
      has_worktree[branch] = true
      local pr_num = item.worktree.path:match("/pr%-(%d+)$")
      if not pr_num and pr_by_branch[branch] then
        pr_num = tostring(pr_by_branch[branch])
      end
      local title = pr_num and ("#" .. pr_num .. " " .. branch) or branch
      local subtitle = (item.head and item.head.subject and item.head.subject ~= "" and item.head.subject)
        or item.worktree.path
      local detail = item.display and item.display.symbols
      if detail == "" then detail = nil end
      local id = "wt:" .. item.worktree.path
      items[#items + 1] = {
        id = id,
        title = title,
        subtitle = subtitle,
        detail = detail,
        icon = "branch",
      }
      meta[id] = { path = item.worktree.path, label = title }
    end
  end

  for _, pr in ipairs(sorted_prs) do
    if pr.state == "OPEN" and pr.headRefName and not has_worktree[pr.headRefName] then
      local num = tostring(pr.number)
      local id = "pr:" .. num
      local title = "#" .. num .. " " .. pr.headRefName
      items[#items + 1] = {
        id = id,
        title = title,
        subtitle = pr.title or "",
        detail = "open PR",
        icon = "branch",
      }
      meta[id] = { number = num, label = title }
    end
  end

  return items, meta
end

local function switch_worktree(repodir, target, create)
  local script = create
    and "wt switch --create --no-cd --format json $argv[1]"
    or "wt switch --no-cd --format json $argv[1]"
  local r, err = run({ "fish", "-c", script, "--", target }, repodir)
  if not (r and r.ok) then
    error("Worktrunk failed for " .. target .. ": " .. trim(r and r.stderr or err), 0)
  end
  local decoded = rex.json.decode(r.stdout)
  if type(decoded) ~= "table" or type(decoded.path) ~= "string" or decoded.path == "" then
    error("Worktrunk returned no path for " .. target, 0)
  end
  return decoded.path
end

local function open_worktree_tab(ctx)
  if not ctx.session_id then
    error("A Rex session is required", 0)
  end

  local repodir = resolve_current_repo(ctx) or pick_repo()
  if not repodir then return end

  local wt_res, wt_err = run({ "wt", "list", "--format=json" }, repodir)
  if not (wt_res and wt_res.ok) then
    error("Cannot list worktrees: " .. trim(wt_res and wt_res.stderr or wt_err), 0)
  end
  local worktrees = rex.json.decode(wt_res.stdout)

  local prs = {}
  local gh_res = run({
    "gh", "pr", "list", "--state", "all", "--limit", "100",
    "--json", "number,headRefName,state,title,updatedAt",
  }, repodir)
  if gh_res and gh_res.ok and trim(gh_res.stdout) ~= "" then
    local ok, decoded = pcall(rex.json.decode, gh_res.stdout)
    if ok and type(decoded) == "table" then prs = decoded end
  end

  local items, meta = build_items(worktrees, prs)
  local choice = rex.ui.pick({
    title = "Open worktree tab",
    placeholder = "Filter worktrees / PRs, or type a branch to create",
    items = items,
    allow_other = true,
  })
  if choice == nil then return end

  local path, label
  if type(choice) == "table" then
    local branch = trim(choice.text)
    if branch == "" then return end
    local ref = run({ "git", "rev-parse", "--verify", "--quiet", branch .. "^{commit}" }, repodir)
    local exists = ref and ref.ok
    path = switch_worktree(repodir, branch, not exists)
    label = branch
  elseif choice:sub(1, 3) == "wt:" then
    local info = meta[choice]
    path, label = info.path, info.label
  elseif choice:sub(1, 3) == "pr:" then
    local info = meta[choice]
    path = switch_worktree(repodir, "pr:" .. info.number, false)
    label = info.label
  else
    return
  end

  local result, err = rex.call("session.new_window", {
    session_id = ctx.session_id,
    window_label = label,
    focus = true,
    layout = {
      block = {
        flavor = "com.superlogical.terminal.shell",
        options = { cwd = path },
      },
    },
  })
  if not result then error(err, 0) end
  if result.window_id then
    -- Work around Rex macOS races: queued session.select after rex.ui.pick + session.new_window
    -- arrives before the app learns of the new window or before the picker finishes restoring focus.
    -- Spawn a detached helper that waits briefly and calls `rex -C <client> do session.select`.
    if ctx.client_id then
      rex.exec.start({
        "sh", "-c",
        'sleep 0.15 && exec rex -C "$1" do session.select "session_id=$2" "window_id=$3"',
        "_",
        ctx.client_id,
        ctx.session_id,
        result.window_id,
      }, { env = exec_env(), detach = true })
    else
      rex.client.queue("session.select", {
        session_id = ctx.session_id,
        window_id = result.window_id,
      })
    end
  end
  return result
end

rex.action{
  name = "worktree_picker",
  title = "Open Worktree Tab…",
  description = "Pick a worktree or open PR, or type a new branch name to create one in a new tab.",
  category = "Session",
  keywords = "worktree pr branch tab git",
  run = open_worktree_tab,
}
