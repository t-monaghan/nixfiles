# Rex shortcuts

On both macOS laptops, Home Manager installs the Rex Lua configuration and session scripts in `~/.config/rex/` and includes `~/.config/rex/ssh_config` in `~/.ssh/config`. `programs.rex.package` is `null` so `Rex.app` (installed separately) provides the only macOS `rex` binary and runs the macOS server. Run `rex terminfo setup` once for terminfo and the SSH guard. The Home Manager Rex server service stays disabled.

No shortcut requires a prefix. Hold **Cmd-Shift** for the keys in the first table. The second table lists the other shortcuts. Alt is the Option key on macOS.

| Key | Action |
| --- | --- |
| `h` / `j` / `k` / `l` | Focus pane left / down / up / right |
| `Ctrl-h` / `Ctrl-j` / `Ctrl-k` / `Ctrl-l` | Resize pane in that direction by 5 percent |
| `z` | Toggle pane zoom |
| `x` | Close pane |
| `c` | New tab |
| `n` | Next tab |
| `1`–`9` | Select tab |
| `,` | Rename tab |
| `s` | Existing Rex session picker |
| `g` | Pick a cached `cultureamp` repo (or type `[org/]repo [dir]` / URL) to clone into `~/dev` and open in a new session |
| `a` | Toggle between the two most recently visited sessions |
| `]` / `[` | Next / previous session in Rex's session order |
| `Ctrl-n` | New session |
| `r` | Reload Rex configuration without creating sessions |

| Shortcut | Action |
| --- | --- |
| **Alt-u** | Split down |
| **Alt-i** | Split down with the new pane approximately 12 terminal rows high; use at most half the height in a small pane |
| **Alt-o** | Split right |
| **Ctrl-Tab** | Navigate back to the previous pane, tab, or session (`client.navigate.back`) |
| **Ctrl-Shift-Tab** | Navigate forward (`client.navigate.forward`) |
| **Cmd-k** | Rex's **Go to Anything** picker |
| **Cmd-o** | Pick a zoxide directory and open it as a new named session |
| **Cmd-.** | Open Rex's **View Activity** popup |
| **Cmd-Shift-p** | Rex's native command palette (default) |
| **Cmd-r** | Rename tab |
| **Cmd-w** | Close pane (block) |
| **Cmd-Shift-f** | Open pi with Kimi K3 in a focused floating terminal |
| **Alt-Shift-/** (**Alt-?**) | Show configured Rex bindings in a searchable popup; **Esc** closes it |
| **Alt-Shift-p** | Open a worktree or PR (or create a new branch worktree) as a new tab in the current session |
| **Alt-Shift-o** | Always pick a repository under `~/dev`, then open or create a worktree / PR in its own session |
| **Ctrl-Alt-Shift-w** | Close current PR / worktree session |

**Alt-Shift-r** is reserved for OmniWM's `raiseAllFloatingWindows` action.

These shortcuts do not conflict with the configured OmniWM shortcuts in `modules/tools/omniwm.nix`. OmniWM uses Option for window focus and Control-Option for column selection. Rex uses Cmd-Shift, with Control added for resize and secondary actions, except for Alt-u/i/o for splits, Ctrl-Tab to toggle recent panes, Cmd-k for Go to Anything, Cmd-o to open a zoxide directory as a session, Cmd-. for View Activity, Cmd-r to rename the tab, Cmd-w to close the pane, Alt-Shift-p for the worktree / PR picker, Alt-Shift-/ for the shortcuts popup, and Ctrl-Alt-Shift-w to close a PR / worktree session. OmniWM uses Alt-Shift-w, so Rex adds Control for its close action. This configuration replaces Rex defaults on the same keys. Shortcuts set in the Rex app override this configuration. Existing arrow-key shortcuts remain available.

**Cmd-Shift-f** starts `pi --model github-copilot/claude-haiku-5.5` in a new floating terminal inside the current Rex window. The terminal occupies 80 percent of the window width and height. Exit pi to close the terminal. Each press starts a new pi session.

The shortcuts popup reads the current server configuration with `rex keymap`. It lists configured bindings and their arguments, not Rex defaults or shortcuts set in the app. It does not execute bindings. Press **Esc** to close the popup and return to the terminal.

Enable **New Quick Switcher** in the Rex command palette to make **Go to Anything** show sessions, blocks (panes), and processes in one list.

## Worktree / PR picker

Press **Alt-Shift-p** to open Rex's native picker (`rex.ui.pick`) for worktrees and open GitHub PRs, and open the selection as a new tab in the current session.

When the focused terminal's local foreground process is inside a Git repository, **Alt-Shift-p** uses that repository directly. Otherwise (no local directory, not a Git repository, or inside SSH / Mosh), it first asks you to pick a repository from zoxide entries under `~/dev`. Press **Alt-Shift-o** to always pick a repository under `~/dev` first and open the selection in its own session (`repo #123` or `repo: branch`), reusing an existing session with the same label if one is open.

In the worktree / PR picker:

- Select an existing worktree to open a new tab in that worktree's directory.
- Select an open GitHub PR without a worktree to create it via the configured `wt` fish wrapper and open it as a new tab.
- Type any branch name that is not in the list and confirm (`allow_other = true`) to create the worktree via `wt switch` (adding `--create` when the branch does not exist yet in Git) and open it as a new tab.

Tab labels use `#123 branch` when a PR number is available, or `branch` otherwise. If GitHub is unavailable, existing worktrees remain listed.

**Ctrl-Alt-Shift-w** destroys the current PR / worktree session and closes all its terminals. It does not delete the worktree or close the GitHub PR. The action refuses labels outside the `repo #123` / `repo: branch` formats. Use Rex's normal close action for other sessions.

## Navigation history

**Ctrl-Tab** (`client.navigate.back`) and **Ctrl-Shift-Tab** (`client.navigate.forward`) move back and forward through Rex's built-in navigation history across panes, tabs, and sessions.

## Recent-session history

On desktop macOS hosts, Home Manager starts the `rex-session-history` LaunchAgent. It runs `track-sessions.lua` with `Rex.app`'s bundled `rex` CLI. It retries when Rex is not running; it does not start or restart Rex Server.

The process records session attachments for each Rex app client in `$XDG_STATE_HOME/rex/session-history.json`, or `~/.local/state/rex/session-history.json`. Normal session changes, including picker and mouse selection, attach the app to the selected session. The `last_session` action selects the most recent recorded session other than the current session. Closed sessions are skipped. History survives configuration reloads and process restarts.

Rex does not expose an active-session event. Focus changes between already-attached sessions in multiple Rex app windows cannot be tracked with attachment events. The toggle is intended for normal single-window session switching on one server. The LaunchAgent does not track remote servers or run on Linux.

After Home Manager activation, press **Cmd-Shift-r** to reload Rex configuration. Visit another session after the LaunchAgent starts to establish recent-session history.

Check `init.lua` with Rex's `config check` command. Run `modules/tools/rex.test.mjs` and `modules/tools/rex/*.test.mjs` with Node's test runner to check history, direct shortcuts, OmniWM conflicts, session creation and reuse, PR labels, and picker cancellation. The tests require Rex and `PI_SESSION_TEMP`.
