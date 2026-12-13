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
```bash
nix flake update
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
```bash
mkdir -p ~/.config/sops/age

TMP_KEY=$(mktemp -p /dev/shm)
install -m 600 ~/.ssh/id_ed25519 "$TMP_KEY"
ssh-keygen -p -N "" -f "$TMP_KEY"
ssh-to-age -private-key -i "$TMP_KEY" -o ~/.config/sops/age/keys.txt
chmod 600 ~/.config/sops/age/keys.txt
rm -f "$TMP_KEY"
```

## Editing & Rotating Keys
```bash
# Edit a host's secrets:
sops secrets/hosts/vps.yaml

# Generate a password hash:
mkpasswd -m yescrypt

# Derive a host or user Age key to add to .sops.yaml:
ssh-to-age < /etc/ssh/ssh_host_ed25519_key.pub
ssh-to-age < ~/.ssh/id_ed25519.pub

# After updating .sops.yaml, re-encrypt affected files and stage them:
sops updatekeys secrets/hosts/<hostname>.yaml
git add .sops.yaml secrets/
```

## Using Secrets in NixOS Modules
Secrets default to `secrets/hosts/<hostname>.yaml`:
```nix
sops.secrets."custom-token" = {
  owner = "tim";
  group = "users";
  mode = "0400";
};
# Path at runtime: config.sops.secrets."custom-token".path
```

# Eduroam
Download the eduroam script from [cat.eduroam.org](https://cat.eduroam.org/), enter a shell with `dbus-python`, and run it:
```bash
nix-shell -p "python3.withPackages (ps: with ps; [ dbus-python ])"
python ./location/eduroamscript
```
In `nmtui`, edit the eduroam connection and enable "Store password for all users" so you aren't prompted on every login.
