# Remote hosts (`dolomite` and `craton`)

Do not run commands on `dolomite` or `craton` directly over SSH. Present the
fish command for the user to run manually in their Rex session on that host.

After the user runs the command, read the output with `rex capture`:

- List sessions on the host if you do not know the session name:
  `rex -S <host> ls`
- Capture the block's screen and scrollback:
  `rex -S <host> capture -s <session> --trim`
  (add `-w <window>` or `-b <block>` if needed)

Where `<host>` is `dolomite` or `craton`.
