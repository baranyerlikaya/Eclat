# Branch policy

Work on the existing `design/monochrome-music` branch unless the user explicitly selects another branch. Never create a local or remote branch without the user's explicit permission. This includes temporary branches and branches created by worktree or automation commands.

# Before submitting a build candidate

Run two checks before pushing a revision for an iOS build.

1. Run `bash Packaging/preflight.sh` with Swift 6.2 or later. It parses iOS and macOS sources and compiles and runs the coordinated file regression test with optimizations.
2. Independently test the changed behavior. Compile the affected paths where possible and exercise failures as well as success. Syntax checks alone miss Swift ownership and isolation errors.

Report what was exercised and which Apple SDK or device checks remain unverified. Leave remote builds to the repository owner unless explicitly requested.
