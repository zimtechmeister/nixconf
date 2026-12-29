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

    ensureHubKey = pkgs.writeShellApplication {
      name = "beszel-hub-ensure-ssh-key";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.openssh
      ];
      text = ''
        trap 'rm -f ${lib.escapeShellArg "${pubKey}.tmp"}' EXIT
        mkdir -p ${lib.escapeShellArg keyDir}
        if [ ! -f ${lib.escapeShellArg privKey} ]; then
          ssh-keygen -t ed25519 -N "" -C "" -q -f ${lib.escapeShellArg privKey}
          chmod 0600 ${lib.escapeShellArg privKey}
        fi
        if [ ! -f ${lib.escapeShellArg pubKey} ] || [ ${lib.escapeShellArg privKey} -nt ${lib.escapeShellArg pubKey} ]; then
          ssh-keygen -y -f ${lib.escapeShellArg privKey} > ${lib.escapeShellArg "${pubKey}.tmp"}
          mv -f ${lib.escapeShellArg "${pubKey}.tmp"} ${lib.escapeShellArg pubKey}
        fi
      '';
    };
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
      (lib.getExe ensureHubKey)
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
