{self, ...}: {
  flake.nixosModules.t3code = {
    lib,
    pkgs,
    ...
  }: let
    t3code = self.packages.${pkgs.stdenv.hostPlatform.system}.t3code;
    agentTools = with pkgs; [
      antigravity-cli
      antigravity-hub
      antigravity-acp
    ];
  in {
    environment.systemPackages = [t3code] ++ agentTools;

    systemd.services.t3code = {
      description = "T3 Code headless server";
      after = ["network-online.target"];
      wants = ["network-online.target"];
      wantedBy = ["multi-user.target"];

      unitConfig = {
        StartLimitIntervalSec = 300;
        StartLimitBurst = 5;
      };

      environment = {
        HOME = "/home/tim";
        T3CODE_HOME = "/home/tim/.t3";
      };

      path =
        agentTools
        ++ (with pkgs; [
          bash
          curl
          diffutils
          fd
          gawk
          git
          gnutar
          gzip
          jq
          openssh
          ripgrep
          which
          xz
        ]);

      serviceConfig = {
        Type = "simple";
        User = "tim";
        Group = "users";
        WorkingDirectory = "/home/tim";
        ExecStart = "${lib.getExe' t3code "t3"} serve --host 127.0.0.1 --port 3773";
        KillMode = "mixed";
        TimeoutStopSec = 90;
        OOMPolicy = "continue";
        Restart = "always";
        RestartSec = 5;
        OOMScoreAdjust = 100;
        ManagedOOMPreference = "avoid";
      };
    };
  };
}
