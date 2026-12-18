{
  flake.nixosModules.beszel = {
    config,
    lib,
    pkgs,
    ...
  }: let
    hubCfg = config.services.beszel.hub;
    keyDir = "${hubCfg.dataDir}/beszel_data";
    privKey = "${keyDir}/id_ed25519";
    pubKey = "${keyDir}/id_ed25519.pub";

    ensureHubKey = pkgs.writeShellScript "beszel-hub-ensure-ssh-key" ''
      set -euo pipefail
      trap '${pkgs.coreutils}/bin/rm -f "${pubKey}.tmp"' EXIT
      ${pkgs.coreutils}/bin/mkdir -p "${keyDir}"
      if [ ! -f "${privKey}" ]; then
        ${pkgs.openssh}/bin/ssh-keygen -t ed25519 -N "" -C "" -q -f "${privKey}"
        ${pkgs.coreutils}/bin/chmod 0600 "${privKey}"
      fi
      ${pkgs.openssh}/bin/ssh-keygen -y -f "${privKey}" > "${pubKey}.tmp"
      ${pkgs.coreutils}/bin/mv -f "${pubKey}.tmp" "${pubKey}"
    '';
  in {
    services.beszel.hub = {
      enable = true;
      host = "127.0.0.1";
      port = 8090;
      environment = {
        APP_URL = "https://beszel.zechmeister.top";
      };
    };

    # Ensure the hub's SSH keypair (and derived .pub file) exist before beszel-hub
    # serves so the local beszel-agent can load the public key via LoadCredential
    # without manual key copying or extra secrets.
    systemd.services.beszel-hub.serviceConfig.ExecStartPre = lib.mkBefore [
      "${ensureHubKey}"
    ];

    services.beszel.agent = {
      enable = true;
      openFirewall = false;
      smartmon.enable = true;
      environment = {
        LISTEN = "127.0.0.1:45876";
        KEY_FILE = "%d/beszel-key";
        GPU_COLLECTOR = [
          "intel_gpu_top"
          "intel_sysfs"
        ];
      };
    };

    systemd.services.beszel-agent = {
      after = ["beszel-hub.service"];
      requires = ["beszel-hub.service"];
      partOf = ["beszel-hub.service"];
      serviceConfig.LoadCredential = [
        "beszel-key:${pubKey}"
      ];
    };

    services.nginx.virtualHosts."beszel.zechmeister.top" = {
      useACMEHost = "zechmeister.top";
      forceSSL = true;
      locations."/" = {
        proxyPass = "http://127.0.0.1:${toString hubCfg.port}";
        proxyWebsockets = true;
        extraConfig = ''
          proxy_buffering off;
        '';
      };
    };
  };
}
