## Claude Code

Never coauthor any git/github operations with claude.

### Command output

Command output is condensed by `rtk` to save tokens. Treat it as the complete
result: run commands normally and batch related commands into one call.
Truncated results state their recovery path in their own output. Re-run a
command as `rtk bypass <cmd>` only when its result is empty despite expected
output, contradicts its exit code, or is garbled.
