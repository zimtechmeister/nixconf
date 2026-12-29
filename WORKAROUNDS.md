# Temporary Workarounds

This file tracks temporary workarounds (derivation overrides, patches, pinned versions, module hacks) introduced in `nixconf` to work around upstream issues in `nixpkgs` or other flake inputs.

## Convention

Every temporary workaround **must** be documented in two places that are kept in 1-to-1 sync by `nix run .#check-workarounds -- --lint`:

1. **Inline header** directly above the workaround in the `.nix` file:

   ```nix
   # WORKAROUND(short-kebab-id): Brief description of what is broken and how this works around it
   # Upstream: https://github.com/NixOS/nixpkgs/issues/123456
   # Added: 2026-12-26
   # Remove when: Upstream issue/PR is merged into nixos-unstable and builds cleanly without the override
   ```

   - Use a real upstream issue or PR URL whenever one exists (`https://github.com/<owner>/<repo>/issues/<n>` or `/pull/<n>`). If no upstream issue exists yet, use `none — <brief reason>`.
   - When the workaround targets a specific broken package version, also add a Nix evaluation guard when practical so Nix warns automatically once upstream bumps past the broken version, e.g.:
     ```nix
     lib.warnIf (lib.versionAtLeast pkgs.foo.version "1.2.4")
       "WORKAROUND(short-kebab-id): foo >= 1.2.4 may no longer need this override"
     ```

2. **Registry entry** in the table below with the matching `ID`, relative file path, `Upstream` link, `Added` date, and `Remove when` condition.

## Automated Cleanup

The nightly updater on `optiplex3000` runs `nix run .#check-workarounds -- --check-upstream` against all GitHub URLs in this registry. When an upstream issue or PR closes/merges, `optiplex3000` automatically starts a T3 Code thread to test removing the workaround and open a cleanup PR.

## Active Workarounds

| ID | Location | Upstream | Added | Remove when |
| --- | --- | --- | --- | --- |
| `crowdsec-bouncer-nftables-order` | `modules/vps/crowdsec.nix` | https://github.com/NixOS/nixpkgs/issues/476253 | 2026-12-29 | Upstream nixpkgs crowdsec-firewall-bouncer module orders itself after nftables.service |
| `gokapi-working-directory` | `modules/homelab/gokapi.nix` | none — upstream nixpkgs services.gokapi enables DynamicUser without WorkingDirectory | 2026-12-29 | Upstream nixpkgs services.gokapi sets WorkingDirectory or configures an absolute SQLite path by default |
| `pangolin-acme-cert-sync` | `modules/vps/pangolin.nix` | none — Pangolin ACME cert sync logs repeatedly when enabled | 2026-12-29 | Upstream Pangolin fixes ACME cert sync log spam so the default (true) can be restored |
| `t3code-env-example` | `modules/pkgs/t3code/default.nix` | none — nixpkgs t3code.unwrapped build requires .env copied from .env.example | 2026-12-29 | Upstream nixpkgs t3code.unwrapped builds without copying .env.example to .env |
