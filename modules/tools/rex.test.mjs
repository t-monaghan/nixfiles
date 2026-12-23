import { tmpdir } from "node:os";
import assert from "node:assert/strict";
import { existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { spawnSync } from "node:child_process";
import test from "node:test";
import { omniwmSettings } from "./omniwm/settings.test-helper.mjs";

const rex = process.env.REX_BIN_DIR ? join(process.env.REX_BIN_DIR, "rex") : null;
const skip = !rex || !existsSync(rex);

test("Rex direct shortcuts and recent-session history", { skip }, () => {
  const dir = mkdtempSync(join(tmpdir(), "rex-test-"));
  mkdirSync(join(dir, "rex"), { recursive: true });
  const source = resolve("modules/tools/rex");
  try {
    const script = join(dir, "test.lua");
    writeFileSync(script, `
package.path = ${JSON.stringify(source + "/?.lua;")} .. package.path
local json = rex.json
local bindings, actions, handlers, queued = {}, {}, {}, {}
local live = { { session_id = "a" }, { session_id = "b" }, { session_id = "c" } }
local fail_list = { value = false }
local terminal_size = { rows = 80, fail = false }
local pane_focus = { calls = {}, result = { reversed = true, session_id = "b", window_id = "tab:b" } }
local open_session_mock = {
  exec = { ok = true, stdout = (os.getenv("HOME") or "") .. "/dev/nixfiles\\n/opt/other\\n" },
  pick = nil,
  input = nil,
  logs = {},
  created = {},
  exec_starts = {},
}
local mock = {
  json = json,
  log = function(level, msg)
    table.insert(open_session_mock.logs, { level = level, msg = msg })
  end,
  exec = setmetatable({
    start = function(cmd, opts)
      open_session_mock.last_exec_start = { cmd = cmd, opts = opts }
      table.insert(open_session_mock.exec_starts, { cmd = cmd, opts = opts })
      return { pid = 123 }
    end,
  }, {
    __call = function(_, cmd, opts)
      open_session_mock.last_exec = { cmd = cmd, opts = opts }
      if type(open_session_mock.exec) == "function" then
        return open_session_mock.exec(cmd, opts)
      end
      return open_session_mock.exec, open_session_mock.exec_err
    end,
  }),
  ui = {
    pick = function(opts)
      open_session_mock.last_pick = opts
      return open_session_mock.pick
    end,
    input = function(opts)
      open_session_mock.last_input = opts
      return open_session_mock.input
    end,
  },
  bind = function(key, action, args)
    assert(not bindings[key], "Duplicate binding: " .. key)
    bindings[key] = { action = action, args = args }
  end,
  action = function(action) actions[action.name] = action.run end,
  client = { queue = function(action, args) queued.action = action; queued.args = args end },
  on = function(event, handler) handlers[event] = handler end,
  invoke = function(action)
    error("History tracking must not invoke actions or create sessions: " .. action)
  end,
  call = function(method, args)
    if method == "session.focus_block" then
      assert(args.session_id == "a" and args.block_id == "block:focused")
      table.insert(pane_focus.calls, method)
      return {}
    end
    if method == "focus_history.reverse" then
      assert(args == nil or next(args) == nil, "Start a new reversal; do not keep a cursor")
      table.insert(pane_focus.calls, method)
      return pane_focus.result, pane_focus.err
    end
    if method == "com.superlogical.terminal.size" then
      assert(args.session_id == "a" and args.block_id == "block:focused")
      if terminal_size.fail then return nil, "size failed" end
      return { rows = terminal_size.rows }
    end
    if method == "session.new_split" then
      if fail_list.value then return nil, "split failed" end
      queued.split = args
      return { block_ids = { "block:new" } }
    end
    if method == "session.resize_pane" then
      queued.resize = args
      return {}
    end
    if method == "session.create" then
      table.insert(open_session_mock.created, args)
      return { session_id = "created:" .. #open_session_mock.created }
    end
    if method == "session.list" then
      if fail_list.value then return nil, "list failed" end
      return { sessions = live }
    end
    if method == "client.list" then
      return { clients = { { client_id = "app", info = { kind = "app" }, session_ids = { "a" } } } }
    end
    if method == "client.inspect" then
      return { client = { info = { kind = args.client_id == "cli" and "cli" or "app" } } }
    end
    error("Unexpected API call: " .. method)
  end,
}
local env = setmetatable({ rex = mock }, { __index = _G })
local function load(path)
  local file = assert(io.open(path, "r"))
  local code = file:read("*a")
  file:close()
  return setfenv(assert(loadstring(code, "@" .. path)), env)()
end
local history = load(${JSON.stringify(join(source, "history.lua"))})
env.require = function(name)
  if name == "worktree" then return true end
  if name == "session-settings" then return { shortcuts_popup = "/bin/rex-shortcuts-popup" } end
  assert(name == "history"); return history
end
local path = ${JSON.stringify(join(dir, "history.json"))}
history.path = function() return path end
assert(next(history.read(path)) == nil)
local invalid = assert(io.open(path, "w"))
invalid:write('{"app":42}')
invalid:close()
assert(next(history.read(path)) == nil)
local clients = {}
history.record(clients, "app", "a")
history.record(clients, "app", "b")
history.record(clients, "app", "a")
assert(#clients.app == 2 and clients.app[1] == "a" and clients.app[2] == "b")
history.record(clients, "other", "c")
assert(history.previous(clients, "app", "a", { b = true }) == "b")
assert(history.previous(clients, "other", "a", { b = true }) == nil)
history.remove(clients, "b")
assert(history.previous(clients, "app", "a", { b = true }) == nil)
history.write(path, clients)
assert(history.read(path).app[1] == "a")

load(${JSON.stringify(join(source, "init.lua"))})
assert(bindings["cmd+k"].action == "pane.go_to")
assert(bindings["cmd+[Period]"].action == "pane.view_activity")
assert(bindings["cmd+shift+p"] == nil)
assert(bindings["cmd+r"].action == "client.tab.rename")
assert(bindings["cmd+w"].action == "pane.close")
assert(bindings["cmd+shift+f"].action == "pi_kimi_popup")
assert(bindings["alt+shift+[Slash]"].action == "show_shortcuts")
assert(bindings["cmd+shift+[Slash]"] == nil)
assert(bindings["cmd+shift+a"].action == "last_session")
assert(bindings["ctrl+tab"].action == "client.navigate.back")
assert(bindings["ctrl+shift+tab"].action == "client.navigate.forward")
assert(bindings["cmd+o"].action == "open_session")
assert(bindings["cmd+shift+g"].action == "clone_repo")
assert(bindings["alt+shift+o"].action == "worktree_picker_repo")
assert(bindings["alt+shift+p"].action == "worktree_picker")
assert(bindings["cmd+shift+o"] == nil and bindings["cmd+shift+w"] == nil)
assert(bindings["cmd+shift+ctrl+j"].action == "pane.resize")
assert(bindings["cmd+shift+j"].args.direction == "down")
assert(bindings["alt+u"].action == "pane.split" and bindings["alt+u"].args.direction == "down")
assert(bindings["alt+i"].action == "split_down_small")
assert(bindings["alt+o"].action == "pane.split" and bindings["alt+o"].args.direction == "right")
assert(bindings["cmd+d"] == nil and bindings["cmd+shift+d"] == nil and bindings["cmd+e"] == nil)
assert(bindings["cmd+shift+ctrl+d"] == nil and bindings["cmd+shift+alt+d"] == nil)
assert(not pcall(actions.split_down_small, {}))
actions.split_down_small({ session_id = "a", block_id = "block:focused" })
local split = queued.split
assert(split.session_id == "a" and split.anchor_id == "block:focused")
assert(split.direction == "vertical" and split.side == "after")
assert(math.abs((1 - split.ratio) * terminal_size.rows - 13) < 0.000001 and split.focus == true)
assert(split.layout.block.flavor == "com.superlogical.terminal.shell")
assert(queued.resize.session_id == "a" and queued.resize.direction == "vertical")
assert(queued.resize.before_block_id == "block:focused" and queued.resize.after_block_id == "block:new")
assert(queued.resize.ratio == split.ratio)
for _, rows in ipairs({ 40, 80, 160, 240 }) do
  terminal_size.rows = rows
  actions.split_down_small({ session_id = "a", block_id = "block:focused" })
  assert(math.abs((1 - queued.split.ratio) * rows - 13) < 0.000001)
  assert(queued.resize.ratio == queued.split.ratio)
end
terminal_size.rows = 20
actions.split_down_small({ session_id = "a", block_id = "block:focused" })
assert(queued.split.ratio == 0.5)
terminal_size.rows = 0
assert(not pcall(actions.split_down_small, { session_id = "a", block_id = "block:focused" }))
terminal_size.rows = 80
terminal_size.fail = true
assert(not pcall(actions.split_down_small, { session_id = "a", block_id = "block:focused" }))
terminal_size.fail = false
fail_list.value = true
assert(not pcall(actions.split_down_small, { session_id = "a", block_id = "block:focused" }))
fail_list.value = false
assert(bindings["cmd+shift+ctrl+n"].action == "session.new")
assert(bindings["alt+shift+c"] == nil)
assert(bindings["cmd+shift+r"].action == "client.config.reload")
for key in pairs(bindings) do
  assert((key == "alt+u" or key == "alt+i" or key == "alt+o" or key == "cmd+k" or key == "cmd+o" or key == "cmd+r" or key == "cmd+w" or key == "alt+shift+p" or key == "alt+shift+o"
    or key == "alt+shift+[Slash]" or key == "alt+shift+ctrl+w" or key == "ctrl+tab" or key == "ctrl+shift+tab" or key == "cmd+[Period]"
    or key:find("cmd+shift+", 1, true) == 1) and not key:find(">", 1, true))
end
local home = os.getenv("HOME") or ""
-- open_session: zoxide failure logs warning and does not prompt
open_session_mock.exec = { ok = false, stderr = "zoxide missing" }
actions.open_session()
assert(#open_session_mock.logs == 1 and open_session_mock.logs[1].level == "warn")
assert(open_session_mock.last_pick == nil and #open_session_mock.created == 0)
-- open_session: cancelled pick stops before input/create
open_session_mock.exec = { ok = true, stdout = home .. "/dev/nixfiles\\n/opt/other\\n" }
open_session_mock.pick = nil
actions.open_session()
assert(#open_session_mock.last_pick.items == 2)
assert(open_session_mock.last_pick.items[1].id == home .. "/dev/nixfiles")
assert(open_session_mock.last_pick.items[1].title == "nixfiles")
assert(open_session_mock.last_pick.items[1].subtitle == "~/dev/nixfiles")
assert(open_session_mock.last_pick.items[2].subtitle == "/opt/other")
assert(open_session_mock.last_input == nil and #open_session_mock.created == 0)
-- open_session: cancelled input stops before create
open_session_mock.pick = home .. "/dev/nixfiles"
open_session_mock.input = nil
actions.open_session()
assert(open_session_mock.last_input.value == "nixfiles")
assert(#open_session_mock.created == 0)
-- open_session: confirmed input creates and selects session
open_session_mock.input = "my-nixfiles"
actions.open_session()
assert(#open_session_mock.created == 1)
assert(open_session_mock.created[1].label == "my-nixfiles")
assert(open_session_mock.created[1].initial_windows[1].layout.block.options.cwd == home .. "/dev/nixfiles")
assert(queued.action == "session.select" and queued.args.session_id == "created:1")
queued.action = nil
-- open_session: caps zoxide list at 2000 items
local many = {}
for i = 1, 2005 do many[i] = "/dir/" .. i end
open_session_mock.exec = { ok = true, stdout = table.concat(many, "\\n") .. "\\n" }
open_session_mock.pick = nil
actions.open_session()
assert(#open_session_mock.last_pick.items == 2000)

-- clone_repo: cold cache failure logs warning and still opens picker with allow_other
local cache_file = ${JSON.stringify(join(dir, "rex", "cultureamp-repos.json"))}
local created_before = #open_session_mock.created
local logs_before = #open_session_mock.logs
open_session_mock.exec = { ok = false, stderr = "gh auth failed" }
open_session_mock.pick = nil
actions.clone_repo()
assert(#open_session_mock.logs == logs_before + 1 and open_session_mock.logs[#open_session_mock.logs].level == "warn")
assert(open_session_mock.last_pick.title == "Clone GitHub repo" and open_session_mock.last_pick.allow_other == true)
assert(#open_session_mock.last_pick.items == 0)
assert(#open_session_mock.created == created_before and #open_session_mock.exec_starts == 0)

-- clone_repo: cold cache success populates picker and skips redundant background refresh
open_session_mock.exec = function(cmd)
  if cmd[1] == "sh" then
    local f = assert(io.open(cache_file, "w"))
    f:write(json.encode({
      { name = "my-repo", nameWithOwner = "cultureamp/my-repo", description = "Main app" },
      { name = "no-desc", nameWithOwner = "cultureamp/no-desc", description = "" },
    }))
    f:close()
    return { ok = true }
  end
  return { ok = false }
end
open_session_mock.pick = "cultureamp/my-repo"
actions.clone_repo()
assert(#open_session_mock.last_pick.items == 2)
assert(open_session_mock.last_pick.items[1].id == "cultureamp/my-repo" and open_session_mock.last_pick.items[1].title == "my-repo" and open_session_mock.last_pick.items[1].subtitle == "Main app")
assert(open_session_mock.last_pick.items[2].subtitle == "cultureamp/no-desc")
assert(#open_session_mock.exec_starts == 0)
local c0 = open_session_mock.created[#open_session_mock.created]
local o0 = c0.initial_windows[1].layout.block.options
assert(c0.label == "my-repo" and o0.cwd == home)
assert(o0.command[1] == "fish" and o0.command[5] == "https://github.com/cultureamp/my-repo" and o0.command[6] == home .. "/dev/my-repo")
assert(queued.action == "session.select" and queued.args.session_id == "created:" .. #open_session_mock.created)

-- clone_repo: warm cache cancels or blank input without refreshing or creating a session
created_before = #open_session_mock.created
open_session_mock.exec = { ok = false }
open_session_mock.pick = nil
actions.clone_repo()
assert(#open_session_mock.last_pick.items == 2)
assert(#open_session_mock.created == created_before and #open_session_mock.exec_starts == 0)
open_session_mock.pick = { text = "   " }
actions.clone_repo()
assert(#open_session_mock.created == created_before and #open_session_mock.exec_starts == 0)

-- clone_repo: warm cache typed bare repo defaults to cultureamp org and triggers detached refresh
open_session_mock.exec = { ok = false }
open_session_mock.pick = { text = "my-repo" }
actions.clone_repo()
assert(open_session_mock.last_exec.cmd[1] == "test" and open_session_mock.last_exec.cmd[3] == home .. "/dev/my-repo")
assert(#open_session_mock.exec_starts == 1 and open_session_mock.last_exec_start.opts.detach == true)
assert(open_session_mock.last_exec_start.cmd[1] == "sh" and open_session_mock.last_exec_start.cmd[5] == cache_file)
local c1 = open_session_mock.created[#open_session_mock.created]
local o1 = c1.initial_windows[1].layout.block.options
assert(c1.label == "my-repo" and o1.cwd == home)
assert(o1.command[1] == "fish" and o1.command[5] == "https://github.com/cultureamp/my-repo" and o1.command[6] == home .. "/dev/my-repo")
assert(queued.action == "session.select" and queued.args.session_id == "created:" .. #open_session_mock.created)

-- clone_repo: org/repo with custom dir
open_session_mock.exec = { ok = false }
open_session_mock.pick = { text = "octocat/hello-world custom-dir" }
actions.clone_repo()
local c2 = open_session_mock.created[#open_session_mock.created]
local o2 = c2.initial_windows[1].layout.block.options
assert(c2.label == "custom-dir")
assert(o2.command[5] == "https://github.com/octocat/hello-world" and o2.command[6] == home .. "/dev/custom-dir")

-- clone_repo: full HTTPS and SSH URLs strip .git for directory and label
open_session_mock.exec = { ok = false }
open_session_mock.pick = { text = "https://github.com/octocat/hello-world.git" }
actions.clone_repo()
local c3 = open_session_mock.created[#open_session_mock.created]
local o3 = c3.initial_windows[1].layout.block.options
assert(c3.label == "hello-world")
assert(o3.command[5] == "https://github.com/octocat/hello-world.git" and o3.command[6] == home .. "/dev/hello-world")

open_session_mock.exec = { ok = false }
open_session_mock.pick = { text = "git@github.com:octocat/ssh-repo.git" }
actions.clone_repo()
local c4 = open_session_mock.created[#open_session_mock.created]
local o4 = c4.initial_windows[1].layout.block.options
assert(c4.label == "ssh-repo")
assert(o4.command[5] == "git@github.com:octocat/ssh-repo.git" and o4.command[6] == home .. "/dev/ssh-repo")

-- clone_repo: existing directory skips git clone and opens shell in ~/dev/<repo>
open_session_mock.exec = { ok = true }
open_session_mock.pick = { text = "existing-repo" }
actions.clone_repo()
local c5 = open_session_mock.created[#open_session_mock.created]
local o5 = c5.initial_windows[1].layout.block.options
assert(c5.label == "existing-repo" and o5.cwd == home .. "/dev/existing-repo" and o5.command == nil)
assert(actions.last_pane == nil)

local ok = pcall(actions.last_session, { client_id = "app", session_id = "a" })
assert(not ok, "A missing previous session must not switch to an arbitrary session")
assert(not pcall(actions.last_session, {}))

load(${JSON.stringify(join(source, "track-sessions.lua"))})
handlers.client_connected({ session_id = "b" }, { client_id = "app", session_id = "b" })
actions.last_session({ client_id = "app", session_id = "b" })
assert(queued.action == "session.select" and queued.args.session_id == "a", json.encode(queued))
handlers.client_connected({ session_id = "a" }, { client_id = "app", session_id = "a" })
actions.last_session({ client_id = "app", session_id = "a" })
assert(queued.args.session_id == "b")
load(${JSON.stringify(join(source, "track-sessions.lua"))})
assert(history.read(path).app[2] == "b", "History must survive tracker restarts")
handlers.client_connected({ session_id = "c" }, { client_id = "cli", session_id = "c" })
assert(history.read(path).cli == nil)
handlers.client_connected({ session_id = "c" }, { client_id = "other", session_id = "c" })
assert(history.read(path).app[1] == "a")
handlers.session_destroyed({}, { session_id = "b" })
assert(not pcall(actions.last_session, { client_id = "app", session_id = "a" }))
history.record(clients, "app", "b")
history.write(path, clients)
live[2], live[3] = nil, nil
assert(not pcall(actions.last_session, { client_id = "app", session_id = "a" }))
fail_list.value = true
assert(not pcall(actions.last_session, { client_id = "app", session_id = "a" }))
return { bindings = bindings }
`);
    const result = spawnSync(rex, ["--autostart=false", "do", script, "--json"], {
      encoding: "utf8",
      env: { ...process.env, XDG_CACHE_HOME: dir },
    });
    assert.equal(result.status, 0, result.stderr);
    const { bindings } = JSON.parse(result.stdout);
    assert.equal(Object.keys(bindings).length, 44);

    const normalise = key => key.toLowerCase().split("+")
      .map(part => ({ command: "cmd", option: "alt", control: "ctrl" })[part] ?? part)
      .sort().join("+");
    const rexKeys = new Set(Object.keys(bindings).map(normalise));
    assert.equal(rexKeys.size, Object.keys(bindings).length, "Duplicate resolved shortcut");
    for (const { binding } of omniwmSettings().hotkeys) {
      if (binding === "Unassigned") continue;
      assert(!rexKeys.has(normalise(binding)), `OmniWM conflict: ${binding}`);
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
