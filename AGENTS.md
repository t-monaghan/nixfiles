# nixfiles

This is the user's NixOS/Home Manager configuration repository. It manages most user-level tooling configuration, including pi's own config (`modules/tools/pi-coding-agent/`), Claude Code config, and other dotfiles.

## Organization

- `hosts/`: Host entry points (`tom.monaghan1.nix`, `tmonaghan.nix`, `dolomite/`). Each host sets `nixfiles.context` (`host`, `role.{desktop,work,homelab}`, `flakePath`).
- `modules/context.nix`: Schema for `nixfiles.context`.
- `modules/theme/`: Shared base16 palettes (`colours.nix`) and font settings (`fonts.nix`).
- `modules/tools/`: Self-contained per-tool modules. Every configuration key for a given tool across all environments lives in its `modules/tools/<tool>` module.
- Use `just eval <host> <attr>` to inspect the resolved value of any option for a given host.

When making changes to tool configurations, dotfiles, or agent settings, they belong in this repo — not directly in `~/.pi/agent/` or similar paths.

## Tests

Add a test only for logic that can break: parsing, branching, or error handling in scripts and extensions. Do not add tests that:

- Assert literal configuration values, or regex-match configuration source (Nix, Lua, JSON). The configuration is the source of truth; a copy of it in a test finds no bugs.
- Reproduce one fixed bug with large process stubs, unless the logic is likely to change again.
- Run only in one environment (a live binary, one platform, or pi session variables such as `PI_SESSION_TEMP`). Every test must run and pass with `just check` in a normal shell.

Put `*.test.mjs` files beside the code under `modules/tools/`. `just check` runs them.
