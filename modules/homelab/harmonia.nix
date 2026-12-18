{self, ...}: {
  flake.nixosModules.harmonia = {
    config,
    lib,
    pkgs,
    ...
  }: let
    githubKnownHosts = pkgs.writeText "github-known-hosts" ''
      github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl
    '';
    git = "${pkgs.gitMinimal}/bin/git";
    ssh = "${pkgs.openssh}/bin/ssh";
    curl = "${pkgs.curl}/bin/curl";
    journalctl = "${pkgs.systemd}/bin/journalctl";
    nix = "${config.nix.package.out}/bin/nix";
    nixos-rebuild = "${config.system.build.nixos-rebuild}/bin/nixos-rebuild";
    readlink = "${pkgs.coreutils}/bin/readlink";
    tr = "${pkgs.coreutils}/bin/tr";
    deployKey = config.sops.secrets."github-deploy-key".path;
    hcUrlPath = config.sops.secrets."healthchecks-update-url".path;
    harmoniaPasswordPath = config.sops.secrets."harmonia-password".path;
    notifyBin = config.nixconf.monitoring.notifyBin;
  in {
    sops.secrets."github-deploy-key" = {
      owner = "root";
      mode = "0400";
    };

    sops.secrets."healthchecks-update-url" = {
      owner = "root";
      mode = "0400";
    };

    sops.secrets."harmonia-password" = {
      sopsFile = ../../secrets/harmonia.yaml;
      owner = config.services.nginx.user;
      mode = "0400";
      restartUnits = ["nginx.service"];
    };

    # Serve optiplex3000's Nix store as a binary cache (socket-activated, auto-signed),
    # fronted by nginx HTTP Basic Auth on 127.0.0.1:5001 and exposed via Pangolin/newt
    # at https://harmonia.zechmeister.top.
    services.harmonia.cache = {
      enable = true;
      signKeyPaths = [config.sops.secrets."nix-signing-key".path];
      settings = {
        bind = "127.0.0.1:5000";
        priority = 30;
      };
    };

    # Generate bcrypt htpasswd atomically at runtime with 0400 permissions from sops secret
    # so no credentials ever enter /nix/store and restarts never fail overwriting a 0400 file.
    systemd.services.nginx.preStart = lib.mkBefore ''
      (
        umask 0377
        ${tr} -d '\r\n' < ${harmoniaPasswordPath} | \
          ${pkgs.apacheHttpd}/bin/htpasswd -niB nix > /run/nginx/harmonia.htpasswd.tmp
        ${pkgs.coreutils}/bin/mv -f /run/nginx/harmonia.htpasswd.tmp /run/nginx/harmonia.htpasswd
      )
    '';

    services.nginx = {
      enable = true;
      virtualHosts."harmonia.zechmeister.top" = {
        listen = [
          {
            addr = "127.0.0.1";
            port = 5001;
          }
        ];
        basicAuthFile = "/run/nginx/harmonia.htpasswd";
        locations."/" = {
          proxyPass = "http://127.0.0.1:5000";
          extraConfig = ''
            proxy_http_version 1.1;
            proxy_buffering off;
          '';
        };
      };
    };

    # Build and GC-root the vps closure on optiplex3000 so vps can pull everything
    # (including unfree packages like pangolin enterprise) straight from Harmonia.
    system.extraDependencies = [
      self.nixosConfigurations.vps.config.system.build.toplevel
    ];

    # Daily flake updater: updates flake.lock, builds and switches optiplex3000 (+ vps closure)
    # first, and only commits & pushes "nix flake.lock update" if build and switch succeed.
    systemd.services.harmonia-flake-update = {
      description = "Update nixconf flake.lock, build optiplex3000 + vps, and push on success";
      after = ["network-online.target"];
      wants = ["network-online.target"];
      restartIfChanged = false;
      unitConfig.X-StopOnRemoval = false;

      environment =
        config.nix.envVars
        // {
          HOME = "/root";
        };

      path = with pkgs; [
        coreutils
        gnutar
        xz.bin
        gzip
        gitMinimal
        openssh
        config.nix.package.out
      ];

      serviceConfig = {
        Type = "oneshot";
        StateDirectory = "harmonia-updater";
      };

      script = ''
        set -euo pipefail

        hc_url=""
        if [ -r "${hcUrlPath}" ]; then
          hc_url="$(${tr} -d '\r\n' < "${hcUrlPath}")"
          hc_url="''${hc_url%/}"
        fi

        hc_ping() {
          local suffix="''${1:-}"
          local body="''${2:-}"
          [ -n "$hc_url" ] || return 0
          local target="''${hc_url}''${suffix}"
          if [ -n "$body" ]; then
            printf '%s' "$body" | ${curl} -fsS --connect-timeout 5 --max-time 15 --retry 3 \
              -K <(printf 'url = "%s"\n' "''${target//\"/\\\"}") \
              --data-binary @- >/dev/null || true
          else
            ${curl} -fsS --connect-timeout 5 --max-time 15 --retry 3 \
              -K <(printf 'url = "%s"\n' "''${target//\"/\\\"}") >/dev/null || true
          fi
        }

        on_exit() {
          local rc=$?
          if [ "$rc" -ne 0 ]; then
            local tail_logs
            tail_logs="$(${journalctl} -u harmonia-flake-update.service -n 30 --no-pager --output=short-iso 2>&1 || true)"
            hc_ping "/fail" "$tail_logs"
          fi
        }
        trap on_exit EXIT

        hc_ping "/start"

        host="${config.networking.hostName}"
        repo="/var/lib/harmonia-updater/nixconf"
        result_link="/var/lib/harmonia-updater/result"
        branch="master"
        remote="git@github.com:zimtechmeister/nixconf.git"

        export GIT_SSH_COMMAND="${ssh} -i ${deployKey} -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=${githubKnownHosts}"

        if [ ! -d "$repo/.git" ]; then
          ${git} clone --branch "$branch" "$remote" "$repo"
        else
          ${git} -C "$repo" fetch origin "$branch"
          ${git} -C "$repo" checkout -B "$branch" "origin/$branch"
          ${git} -C "$repo" reset --hard "origin/$branch"
          ${git} -C "$repo" clean -fd
        fi

        ${nix} flake update --flake "$repo"

        lockChanged=0
        if ! ${git} -C "$repo" diff --quiet flake.lock; then
          lockChanged=1
        fi

        outPath="$(${nix} eval --raw "''${repo}#nixosConfigurations.''${host}.config.system.build.toplevel.outPath")"
        current="$(${readlink} -f /run/current-system)"

        if [ "$lockChanged" = 0 ] && [ "$outPath" = "$current" ]; then
          echo "No flake.lock changes and $host is already up to date ($current)."
          hc_ping "" "Already up to date ($current)"
          exit 0
        fi

        echo "Building $host (and vps closure)..."
        built="$(${nix} build --out-link "$result_link" --print-out-paths "''${repo}#nixosConfigurations.''${host}.config.system.build.toplevel")"

        switched="no"
        if [ "$built" != "$current" ]; then
          echo "Switching $host to $built..."
          ${nixos-rebuild} switch --store-path "$built"
          switched="yes"
        fi

        pushed="no"
        if [ "$lockChanged" = 1 ]; then
          echo "Build and switch succeeded; committing and pushing flake.lock..."
          ${git} -C "$repo" add flake.lock
          ${git} -C "$repo" \
            -c user.name="$host" \
            -c user.email="tim.zechmeister03@gmail.com" \
            commit -m "nix flake.lock update"
          ${git} -C "$repo" push origin "HEAD:''${branch}"
          pushed="yes"
        fi

        summary="$(printf 'Built: %s\nSwitched: %s\nflake.lock pushed: %s\n' "$built" "$switched" "$pushed")"
        hc_ping "" "$summary"
        printf '%s' "$summary" | ${notifyBin} \
          --priority low \
          --tags white_check_mark \
          "[$host] Flake updated" || true
      '';
    };

    systemd.timers.harmonia-flake-update = {
      description = "Daily nixconf flake update and cache build";
      wantedBy = ["timers.target"];
      timerConfig = {
        OnCalendar = "02:00";
        RandomizedDelaySec = "15min";
        Persistent = true;
      };
    };
  };
}
