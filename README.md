# Installation & Remote Deployment

1. **Boot the target** into a Linux rescue environment (e.g. VPS rescue system) or the [NixOS minimal ISO](https://nixos.org/download.html#nixos-iso) with `root` SSH access:
   ```bash
   # If booting from USB:
   sudo dd bs=4M conv=fsync oflag=direct status=progress if=<path-to-image> of=/dev/sdX
   # On the live ISO, set a temporary root password for SSH:
   sudo passwd root
   ```

2. **Pre-generate the host SSH key** locally so its Age key can be added to `.sops.yaml` before installing (example host: `vps`):
   ```bash
   TMP_DIR=$(mktemp -d)
   mkdir -p "$TMP_DIR/etc/ssh"
   ssh-keygen -t ed25519 -N "" -C "root@vps" -f "$TMP_DIR/etc/ssh/ssh_host_ed25519_key"
   chmod 600 "$TMP_DIR/etc/ssh/ssh_host_ed25519_key"
   ```

3. **Register the host key in SOPS** — derive its Age key, add/update `&host_<host>` in `.sops.yaml`, ensure `secrets/hosts/<host>.yaml` has `root-password-hash` and `tim-password-hash` (plus any host-specific secrets), then re-encrypt and stage:
   ```bash
   ssh-to-age < "$TMP_DIR/etc/ssh/ssh_host_ed25519_key.pub"
   sops updatekeys secrets/hosts/vps.yaml
   git add .sops.yaml secrets/hosts/vps.yaml
   ```

4. **Deploy with `nixos-anywhere`** and clean up:
   ```bash
   nix run github:nix-community/nixos-anywhere -- \
     --extra-files "$TMP_DIR" \
     --flake .#vps \
     root@<target-ip>

   rm -rf "$TMP_DIR"
   ```
   > [!NOTE]
   > For hosts whose `disko.nix` uses a disk encryption key file (e.g. `tower`), also pass:
   > `--disk-encryption-keys /tmp/disk.key <(printf '%s' '<passphrase>')`

# Hardware

```bash
sudo nix run nixpkgs#nixos-facter -- -o facter.json
sudo chown $USER:users facter.json
sudo chmod 644 facter.json
```
> [!NOTE]
> When swapping hardware, regenerate `facter.json`.

# Secure Boot

1. Put Secure Boot into **Setup Mode** in UEFI (e.g. "Reset to Setup Mode") so keys can be enrolled automatically.

   > [!WARNING]
   > - On ThinkPads, do **not** select "Clear All Secure Boot Keys"; use "Reset to Setup Mode" to avoid deleting `dbx`.
   > - On Framework 13 (Core Ultra), delete PK/KEK/DB keys individually rather than using "Erase all Secure Boot settings".

2. Boot into NixOS and rebuild. Limine + `sbctl` will automatically generate (`/var/lib/sbctl`) and enroll keys:
   ```bash
   sudo nixos-rebuild switch --flake .
   ```
   > [!NOTE]
   > If auto-enrollment fails on specific firmware, enroll manually or adjust `boot.loader.limine.secureBoot.autoEnrollKeys.extraArgs`:
   > ```bash
   > sudo sbctl enroll-keys --microsoft # useful flags: -m --microsoft, -b --firmware-builtin, -i --ignore-immutable
   > ```
   > For example, `t480` uses `-m -i`.

3. Reboot into UEFI and enable **Secure Boot**, then verify:
   ```bash
   sudo bootctl status
   sudo sbctl status
   ```

# Commands

## Local Rebuild
```bash
sudo nixos-rebuild switch --flake .#tower
# or with nh:
nh os switch
```

## Remote Rebuild / Update
Workstations (`tower`, `t480`) automatically sign local Nix builds (`nix-signing-key`), and remote hosts trust those public keys — so you can build locally and deploy over SSH as `tim` without enabling root SSH or adding `@wheel` to `trusted-users` (example: `vps`):

```bash
nixos-rebuild switch --flake .#vps \
  --target-host tim@<target-ip> \
  --sudo --ask-sudo-password \
  --use-substitutes
```

Or rebuild directly on the remote host from GitHub:
```bash
ssh -t tim@<target-ip> "sudo nixos-rebuild switch --flake github:zimtechmeister/nixconf#vps --refresh"
```

## Update Inputs & Pinned Packages
Inputs are managed with [`tack`](https://github.com/manic-systems/tack) in [`.tack/pins.toml`](.tack/pins.toml) (locked in [`.tack/pins.lock.json`](.tack/pins.lock.json)), which supports following unmerged GitHub/GitLab PR patches declaratively (e.g. `tack patch add <pin> <pr-url>` or `patches = [...]` in `.tack/pins.toml`, automatically dropped on `tack update` once merged upstream).

```bash
tack update
nix run nixpkgs#nix-update -- --flake helium

# Both together:
nix run .#update
```

## Garbage Collection
```bash
sudo nix-collect-garbage -d
sudo nix-store --optimise
```

# Secrets Management (sops-nix)

This repository uses [`sops-nix`](https://github.com/Mic92/sops-nix) with per-host secret files (`secrets/hosts/<hostname>.yaml`), automatically selected as `sops.defaultSopsFile` in [modules/base/secrets.nix](modules/base/secrets.nix).

- **Host SSH keys** (`/etc/ssh/ssh_host_ed25519_key`) decrypt that host's secrets at boot/switch.
- **User SSH/Age keys** (`~/.ssh/id_ed25519`) allow admins to edit all secret files.

## One-Time Setup (Export User Age Key)
Export your SSH private key to `~/.config/sops/age/keys.txt` so `sops` can use it (leave the prompt empty if your key has no passphrase):
```bash
(
  umask 077
  mkdir -p ~/.config/sops/age
  IFS= read -rsp "SSH key passphrase: " SSH_TO_AGE_PASSPHRASE && echo
  export SSH_TO_AGE_PASSPHRASE
  ssh-to-age -private-key -i ~/.ssh/id_ed25519 -o ~/.config/sops/age/keys.txt
)

# Verify it matches `ssh-to-age < ~/.ssh/id_ed25519.pub`:
age-keygen -y ~/.config/sops/age/keys.txt
```

## Adding or Rotating Keys
1. Derive the public Age key and add it to `.sops.yaml` (add a user key to **all** `creation_rules`; add a host key to its host rule and the default rule):
   ```bash
   ssh-to-age < ~/.ssh/id_ed25519.pub
   ssh-to-age < /etc/ssh/ssh_host_ed25519_key.pub
   ```
2. Re-encrypt the affected secret files and stage them.
   > [!IMPORTANT]
   > `sops updatekeys` must be run on a machine that **already has an authorized key**, since SOPS has to decrypt each file before re-encrypting it for the new key.
   ```bash
   # For a single host key change:
   sops updatekeys secrets/hosts/<hostname>.yaml

   # For a user key change (all secret files):
   for f in secrets/hosts/*.yaml; do
     sops updatekeys "$f"
   done

   git add .sops.yaml secrets/
   ```

## Editing Secrets
```bash
# Edit a host's secrets:
sops secrets/hosts/vps.yaml

# Generate a password hash:
mkpasswd -m yescrypt
```

# Eduroam
Download the eduroam script from [cat.eduroam.org](https://cat.eduroam.org/), enter a shell with `dbus-python`, and run it:
```bash
nix-shell -p "python3.withPackages (ps: with ps; [ dbus-python ])"
python ./location/eduroamscript
```
In `nmtui`, edit the eduroam connection and enable "Store password for all users" so you aren't prompted on every login.

# T3 Code (Headless)

Headless T3 Code is configured declaratively in [modules/homelab/t3code.nix](modules/homelab/t3code.nix) (enabled via `self.nixosModules.homelab` on `optiplex3000`, customizable with `nixconf.t3code.*`). It enables user lingering, runs `t3 serve` as a `systemd --user` service on `127.0.0.1:3773`, and applies the cgroup `MemoryLow` / `OOMScoreAdjust` protection chain declaratively.

1. **Import & deploy** `self.nixosModules.t3code` on the target host and rebuild (reboot once on a new host so `user@.service` picks up `OOMScoreAdjust=-900`).

2. **Link T3 Connect** over SSH (without creating an imperative unit) and restart the user service:
   ```bash
   t3 connect link --headless
   systemctl --user restart t3code
   ```
   > [!NOTE]
   > Do not run `t3 up`, `t3 service install`, or `t3 service protect` — the user unit and cgroup/OOM protection are already managed declaratively by NixOS in `/etc/systemd/user/t3code.service`.

3. **Verify** the service, agent cgroup scopes, and T3 Connect reachability:
   ```bash
   systemctl --user status t3code
   journalctl --user -u t3code -n 50   # should log "Agent scopes are on"
   t3 connect status
   ```

# Automated Updates & Local CI

`optiplex3000` acts as both the Harmonia binary cache and the local CI engine (configured in [modules/homelab/harmonia/default.nix](modules/homelab/harmonia/default.nix), customizable via `nixconf.flakeUpdater.*`):

- **Weekly pins check (`nixconf-flake-update.timer`, Sundays 02:30)**: runs `tack update`, runs `nix run .#ci-verify` across all active hosts (`optiplex3000`, `vps`, `t480`, `tower`), custom packages, formatting, and workaround checks.
  - **Green**: commits & pushes `.tack/` to `master`, publishes a green `optiplex3000/ci` GitHub commit status, and warms & GC-roots Harmonia for all hosts.
  - **Red**: leaves `master` untouched, saves the failing `.tack/` and logs under `/var/lib/harmonia-updater/last-failure/`, and starts an isolated worktree T3 Code thread on `optiplex3000` to fix the failure, verify green, and open a PR (deduped if an open `fix/flake-update-*` PR already exists).
  - **Workaround cleanup**: checks tracked upstream GitHub issues/PRs in [WORKAROUNDS.md](WORKAROUNDS.md) and starts a cleanup T3 thread when an upstream issue/PR closes.
- **Weekly garbage collection (`nh-clean.timer`, Sundays 01:00)**: runs once a week right before the Sunday update cycle (`--keep 2 --keep-since 7d`), keeping Harmonia's pinned closures intact all week.
- **Weekly deployment (`harmonia-deploy.timer`, Sundays 03:15)**: pulls `master` (no separate pin update), builds/activates `optiplex3000` (rebooting if kernel/initrd/modules changed), and keeps the `vps` closure cached for the Sunday 04:00 `vps-auto-upgrade`.
- **Weekly store optimisation (`nix-optimise.timer`, Sundays 03:45 / 02:00 on `vps`)**: deduplicates `/nix/store` via hardlinks once a week.

## Manual Verification Commands
```bash
# Run full local CI suite (fmt, workarounds lint, 4 active hosts, custom packages):
nix run .#ci-verify

# Verify clean HEAD and publish green/red optiplex3000/ci commit status on GitHub:
nix run .#ci-verify -- --publish-status

# Lint inline # WORKAROUND(...) headers against WORKAROUNDS.md / check upstream GitHub status:
nix run .#check-workarounds -- --lint
nix run .#check-workarounds -- --check-upstream
```

