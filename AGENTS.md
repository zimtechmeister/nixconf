# Agent Guide for `nixconf`

## Repository Structure

- **Input pinning**: [`tack`](https://github.com/manic-systems/tack) (`.tack/pins.toml` and `.tack/pins.lock.json`), consumed by [`flake.nix`](flake.nix) via `import ./.tack`. Update pins with `tack update`; apply unmerged PR patches with `tack patch add <pin> <pr-url>` or `patches = [...]` in `.tack/pins.toml`.
- **Flake framework**: `flake-parts` with `import-tree ./modules` ([`flake.nix`](flake.nix)).
  - Every `.nix` file under `modules/` is auto-imported unless its filename starts with `_` (e.g. `_wrapper.nix`, `_package.nix`).
- **Formatter**: `alejandra` (`nix fmt -- .`). Always format modified `.nix` files before committing.
- **Secrets**: `sops-nix` with per-host files under `secrets/hosts/<host>.yaml`. Never commit plaintext secrets.
- **Active NixOS hosts**: `optiplex3000`, `vps`, `t480`, `tower`.
  - `papa` is intentionally incomplete (missing `fileSystems`/hardware config) and is excluded from full build verification.

## Verification & PR Workflow (on `optiplex3000`)

This repository uses `optiplex3000` (not GitHub Actions) as its CI/build engine and Harmonia binary cache.

1. **Run the full verification suite locally** (stage any newly created files with `git add` first so Nix flakes sees them):
   ```bash
   nix run .#ci-verify
   ```
   This checks:
   - Formatting (`alejandra --check .`)
   - Workaround lint (`nix run .#check-workarounds -- --lint`)
   - Full `nix build --no-link` of all 4 active NixOS hosts (`optiplex3000`, `vps`, `t480`, `tower`)
   - Full `nix build --no-link` of all flake `packages.x86_64-linux.*`

2. **Before opening or updating a PR**:
   - Ensure `nix run .#ci-verify` exits `0`.
   - Commit and push your branch to `origin`.
   - Publish the green `optiplex3000/ci` GitHub commit status on the pushed HEAD commit:
     ```bash
     nix run .#ci-verify -- --publish-status
     ```
   - Open the PR with `gh pr create` against `master` (never push fixes directly to `master` and never auto-merge autofix/cleanup PRs).
   - If you push additional commits to the PR, re-run `nix run .#ci-verify -- --publish-status` so the latest commit on GitHub is green.

## Temporary Workaround Policy

When fixing a `tack` pins update failure:

1. **Prefer permanent fixes first**: adapt to renamed/deprecated NixOS or Home Manager options, update custom wrappers, or fix stale assertions cleanly.
2. **Prefer an upstream fix PR via `tack` before writing a Nix override**: if an open upstream PR already fixes the regression in a pin (e.g. a `nixpkgs` module/leaf package or a smaller pin like `hyprland`, `noctalia`, `hjem`, `sops-nix`, `disko`), apply it with `tack patch add <pin> <pr-url>` (avoid patching `nixpkgs` if the PR touches core packages and triggers massive rebuilds). `tack update` automatically removes PR patches once merged upstream, so no `WORKAROUNDS.md` entry is needed — just note it in the PR description.
3. **If a Nix-side temporary workaround is required** (e.g. `overrideAttrs`, `override`, custom patch, `mkForce` hack, or pinned dependency):
   - Add a structured inline `# WORKAROUND(<id>):` comment block directly above the workaround:
     ```nix
     # WORKAROUND(<id>): <brief summary of the failure and workaround>
     # Upstream: https://github.com/<owner>/<repo>/issues/<num>
     # Added: YYYY-MM-DD
     # Remove when: <clear condition for removal>
     ```
   - Search upstream (e.g. `NixOS/nixpkgs` issues/PRs) for the relevant issue/PR URL whenever possible so automated staleness checks can detect when it is resolved. If none exists, use `none — <reason>`.
   - Add a Nix version guard (`lib.warnIf (lib.versionAtLeast ...)` or `assert lib.assertMsg`) when the workaround targets a specific broken version.
   - Add a matching row to [`WORKAROUNDS.md`](WORKAROUNDS.md) with the exact same `<id>`.
   - Highlight the temporary workaround in the PR description under a `## Temporary Workarounds` section.
4. **Verify sync**: run `nix run .#check-workarounds -- --lint`.
