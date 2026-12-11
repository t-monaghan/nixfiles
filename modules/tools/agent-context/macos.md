# macOS

When you present a shell command for the user to run, ask if the user wants
you to copy it to the clipboard. Run `pbcopy` only after the user confirms.

If Docker fails during an `aws-sandy` task, check `docker info`. On these
Macs, OrbStack provides Docker; ask the user to start OrbStack if it is not
running.

Do not run `ps` (`/bin/ps`). On macOS, `/bin/ps` is a setuid-root binary that
the sandbox blocks with `Operation not permitted`. To inspect running
processes, use non-setuid alternatives such as `pgrep -fl <pattern>` or `lsof`,
or check binaries and paths directly with `which` or `ls` when process
inspection is not needed.
