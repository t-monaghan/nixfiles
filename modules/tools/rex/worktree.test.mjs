import { tmpdir } from "node:os";
import assert from "node:assert/strict";
import { existsSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { spawnSync } from "node:child_process";
import test from "node:test";

const rex = process.env.REX_BIN_DIR ? join(process.env.REX_BIN_DIR, "rex") : null;
const skip = !rex || !existsSync(rex);

test("worktree_picker opens existing worktrees, PRs, and creates missing branches as tabs", { skip }, () => {
  const dir = mkdtempSync(join(tmpdir(), "rex-worktree-test-"));
  const source = resolve("modules/tools/rex");
  try {
    const script = join(dir, "test.lua");
    writeFileSync(script, `
local json = rex.json
local actions, windows, sessions, created_sessions, queued, started, picks, execs, logs = {}, {}, {}, {}, {}, {}, {}, {}, {}
local state = {
  process = { foreground = { name = "fish", cwd = "/home/user/dev/repo/src" } },
  git_root = { ok = true, stdout = "/home/user/dev/repo\\n" },
  zoxide = { ok = true, stdout = "/home/user/dev/repo\\n/home/user/dev/other\\n" },
  wt_list = {
    ok = true,
    stdout = json.encode({
      schema = 2,
      items = {
        { branch = "main", worktree = { path = "/home/user/dev/repo", main = true } },
        { branch = "feature", worktree = { path = "/home/user/dev/repo/.worktrees/feature" }, head = { subject = "Fix feature" }, display = { symbols = "*" } },
        { branch = "old", worktree = { path = "/home/user/dev/repo/.worktrees/pr-77" } },
        { branch = "fork:refs/pull/42/head", worktree = { path = "/home/user/dev/repo/.worktrees/fork" } },
      },
    }),
  },
  gh_prs = {
    ok = true,
    stdout = json.encode({
      { number = 12, headRefName = "feature", state = "OPEN", title = "Feature", updatedAt = "2026-01-02" },
      { number = 13, headRefName = "new-pr", state = "OPEN", title = "New PR", updatedAt = "2026-01-03" },
      { number = 14, headRefName = "closed", state = "MERGED", title = "Closed PR", updatedAt = "2026-01-01" },
      { number = 42, headRefName = "fork", state = "OPEN", title = "Fork", updatedAt = "2026-01-01" },
    }),
  },
  ref_exists = false,
  wt_switch = { ok = true, stdout = json.encode({ path = "/home/user/dev/repo/.worktrees/created" }) },
  pick_queue = {},
}
local mock = {
  json = json,
  log = function(level, msg) logs[#logs + 1] = { level = level, msg = msg } end,
  action = function(action) actions[action.name] = action.run end,
  block = {
    call = function(creator, method, args)
      assert(creator == "com.superlogical.terminal" and method == "process")
      return state.process
    end,
  },
  ui = {
    pick = function(opts)
      picks[#picks + 1] = opts
      return table.remove(state.pick_queue, 1)
    end,
  },
  exec = setmetatable({
    start = function(argv, opts)
      started[#started + 1] = { argv = argv, opts = opts }
      return { pid = #started }
    end,
  }, {
    __call = function(_, argv, opts)
      execs[#execs + 1] = { argv = argv, cwd = opts and opts.cwd }
      if argv[1] == "git" and argv[4] == "rev-parse" then return state.git_root end
      if argv[1] == "git" and argv[2] == "rev-parse" then
        return { ok = state.ref_exists, stdout = "", stderr = "" }
      end
      if argv[1] == "zoxide" then return state.zoxide end
      if argv[1] == "wt" and argv[2] == "list" then return state.wt_list end
      if argv[1] == "gh" then return state.gh_prs end
      if argv[1] == "fish" then return state.wt_switch end
      error("Unexpected exec: " .. argv[1])
    end,
  }),
  client = {
    queue = function(action, args)
      queued[#queued + 1] = { action = action, args = args }
    end,
  },
  call = function(method, args)
    if method == "session.new_window" then
      windows[#windows + 1] = args
      return { window_id = "win:" .. #windows }
    end
    if method == "session.list" then
      return { sessions = sessions }
    end
    if method == "session.create" then
      created_sessions[#created_sessions + 1] = args
      local created = { session_id = "new-sess:" .. #created_sessions, label = args.label }
      sessions[#sessions + 1] = created
      return created
    end
    error("Unexpected API call: " .. method)
  end,
}
local env = setmetatable({ rex = mock }, { __index = _G })
local file = assert(io.open(${JSON.stringify(join(source, "worktree.lua"))}, "r"))
local code = file:read("*a")
file:close()
setfenv(assert(loadstring(code)), env)()

local ctx = { client_id = "app", session_id = "sess:1", block_id = "blk:1" }

-- Missing session_id fails
assert(not pcall(actions.worktree_picker, {}))

-- 1. Existing worktree opens directly in current session as a tab (skips repo picker)
state.pick_queue = { "wt:/home/user/dev/repo/.worktrees/feature" }
actions.worktree_picker(ctx)
assert(#picks == 1 and picks[1].allow_other == true)
assert(#picks[1].items == 5)
assert(picks[1].items[2].title == "#12 feature" and picks[1].items[2].detail == "*")
assert(picks[1].items[3].title == "#77 old")
assert(picks[1].items[4].title == "#42 fork")
assert(picks[1].items[5].id == "pr:13" and picks[1].items[5].detail == "open PR")
assert(#windows == 1)
assert(windows[1].session_id == "sess:1")
assert(windows[1].window_label == "#12 feature")
assert(windows[1].layout.block.options.cwd == "/home/user/dev/repo/.worktrees/feature")
assert(#started == 1 and started[1].opts.detach == true)
assert(started[1].argv[5] == "app" and started[1].argv[6] == "sess:1" and started[1].argv[7] == "win:1")

-- 2. Open PR calls fish wt switch pr:13 and opens tab
state.pick_queue = { "pr:13" }
state.wt_switch = { ok = true, stdout = json.encode({ path = "/home/user/dev/repo/.worktrees/pr-13" }) }
actions.worktree_picker(ctx)
assert(execs[#execs].argv[1] == "fish" and execs[#execs].argv[5] == "pr:13")
assert(not execs[#execs].argv[3]:find("--create", 1, true))
assert(windows[#windows].window_label == "#13 new-pr")
assert(windows[#windows].layout.block.options.cwd == "/home/user/dev/repo/.worktrees/pr-13")

-- 3. Typing a new branch name creates worktree with --create and opens tab
state.ref_exists = false
state.pick_queue = { { text = "  tfm/new-branch  " } }
state.wt_switch = { ok = true, stdout = json.encode({ path = "/home/user/dev/repo/.worktrees/tfm-new-branch" }) }
actions.worktree_picker(ctx)
assert(execs[#execs].argv[1] == "fish" and execs[#execs].argv[5] == "tfm/new-branch")
assert(execs[#execs].argv[3]:find("--create", 1, true))
assert(windows[#windows].window_label == "tfm/new-branch")
assert(windows[#windows].layout.block.options.cwd == "/home/user/dev/repo/.worktrees/tfm-new-branch")

-- 4. Typing an existing git branch (without worktree) switches without --create
state.ref_exists = true
state.pick_queue = { { text = "existing-branch" } }
state.wt_switch = { ok = true, stdout = json.encode({ path = "/home/user/dev/repo/.worktrees/existing-branch" }) }
actions.worktree_picker(ctx)
assert(execs[#execs].argv[1] == "fish" and execs[#execs].argv[5] == "existing-branch")
assert(not execs[#execs].argv[3]:find("--create", 1, true))
assert(windows[#windows].window_label == "existing-branch")

-- 5. Outside a git repo falls back to zoxide repo picker
local before_windows = #windows
state.process = { foreground = { name = "ssh", cwd = "/home/user/dev/repo" } }
state.pick_queue = { "/home/user/dev/other", nil }
actions.worktree_picker(ctx)
assert(picks[#picks - 1].title == "Select repository")
assert(#windows == before_windows)

-- 6. GitHub failure still shows existing worktrees
state.process = { foreground = { name = "fish", cwd = "/home/user/dev/repo" } }
state.gh_prs = { ok = false, stdout = "", stderr = "offline" }
state.pick_queue = { nil }
actions.worktree_picker(ctx)
assert(#picks[#picks].items == 4)

-- 7. worktree_picker_repo always prompts for repository and opens in its own session
before_windows = #windows
state.process = { foreground = { name = "fish", cwd = "/home/user/dev/repo" } }
state.gh_prs = {
  ok = true,
  stdout = json.encode({
    { number = 12, headRefName = "feature", state = "OPEN", title = "Feature", updatedAt = "2026-01-02" },
    { number = 13, headRefName = "new-pr", state = "OPEN", title = "New PR", updatedAt = "2026-01-03" },
  }),
}
state.pick_queue = { nil }
actions.worktree_picker_repo(ctx)
assert(picks[#picks].title == "Select repository")
assert(#windows == before_windows and #created_sessions == 0)

-- Opens PR worktree as "repo #12" session
state.pick_queue = { "/home/user/dev/other", "wt:/home/user/dev/repo/.worktrees/feature" }
actions.worktree_picker_repo(ctx)
assert(picks[#picks - 1].title == "Select repository")
assert(picks[#picks].title == "Open worktree session")
assert(#windows == before_windows)
assert(#created_sessions == 1)
assert(created_sessions[1].label == "repo #12")
assert(created_sessions[1].initial_windows[1].window_label == "#12 feature")
assert(created_sessions[1].initial_windows[1].layout.block.options.cwd == "/home/user/dev/repo/.worktrees/feature")
assert(queued[#queued].action == "session.select" and queued[#queued].args.session_id == "new-sess:1")

-- Reuses existing session with matching label instead of creating a duplicate
state.pick_queue = { "/home/user/dev/other", "wt:/home/user/dev/repo/.worktrees/feature" }
actions.worktree_picker_repo(ctx)
assert(#created_sessions == 1)
assert(queued[#queued].action == "session.select" and queued[#queued].args.session_id == "new-sess:1")

-- Opens non-PR worktree as "repo: branch" session
state.pick_queue = { "/home/user/dev/other", "wt:/home/user/dev/repo" }
actions.worktree_picker_repo({})
assert(#created_sessions == 2)
assert(created_sessions[2].label == "repo: main")
assert(created_sessions[2].initial_windows[1].window_label == "main")
assert(created_sessions[2].initial_windows[1].layout.block.options.cwd == "/home/user/dev/repo")
assert(queued[#queued].action == "session.select" and queued[#queued].args.session_id == "new-sess:2")

return { ok = true }
`);
    const result = spawnSync(rex, ["--autostart=false", "do", script, "--json"], { encoding: "utf8" });
    assert.equal(result.status, 0, result.stderr);
    assert.deepEqual(JSON.parse(result.stdout), { ok: true });
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
