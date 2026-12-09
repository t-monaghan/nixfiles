## AWS access

Do not run the `aws` CLI with the plain `bash` tool. The plain `bash` tool has
no AWS credentials and the pi sandbox network allowlist
(`~/.pi/agent/sandbox.json`) does not include `*.amazonaws.com`.

For any AWS task, use the `aws_bash` tool through `codemode`
(`tools.aws_bash({ command, profile, region?, timeout? })`). `aws_bash` runs a
sandboxed bash command with AWS credentials for an approved profile and supports
the `aws` CLI, AWS SDK scripts, and DuckDB S3 reads. Never print credentials
(do not run `aws configure export-credentials` or `env`). Do not use the
`aws-sandy` skill or the `imds-broker` MCP server.

## spawn_worktree cleanup

Worktrees created via the `spawn_worktree` tool (or `/spawn`) live **inside the
repo** at `{{ repo_path }}/.worktrees/<sanitized-branch>` (worktrunk's
`worktree-path`, see above). The tool opens the worktree in the current Rex
pane, gives the pane a short change-related name, and replaces the current pi
session with a fresh pi session. It does not create a Rex session or a parallel
agent. Use it only when the user wants to switch the current pane to a worktree.
The in-repo location lets a sandboxed pi remove the worktree later.

To clean one up:

- **Exit the worktree's pi session and leave its directory.** No separate Rex
  session was created. Do not kill the shared Rex session.
- **Remove the worktree with worktrunk**, not raw git — `wt remove <branch>`
  (add `-f` for a dirty worktree, `-D` if the branch is unmerged). This keeps
  worktrunk's state consistent and deletes the `.worktrees/<branch>` dir.
