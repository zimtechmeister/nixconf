{
  perSystem = {
    pkgs,
    lib,
    self',
    ...
  }: let
    checkWorkarounds = pkgs.writeShellApplication {
      name = "check-workarounds";
      runtimeInputs = with pkgs; [
        python3
        gitMinimal
        gh
      ];
      text = ''
        exec ${lib.getExe pkgs.python3} ${./_check-workarounds.py} "$@"
      '';
    };

    ciVerify = pkgs.writeShellApplication {
      name = "ci-verify";
      runtimeInputs = with pkgs; [
        alejandra
        coreutils
        gh
        gitMinimal
        gnused
        jq
        nix
        self'.packages.check-workarounds
      ];
      text = ''
        export CI_VERIFY_SYSTEM=${lib.escapeShellArg pkgs.stdenv.hostPlatform.system}
        ${builtins.readFile ./_ci-verify.sh}
      '';
    };
  in {
    packages = {
      check-workarounds = checkWorkarounds;
      ci-verify = ciVerify;
    };

    apps = {
      check-workarounds = {
        type = "app";
        program = lib.getExe self'.packages.check-workarounds;
        meta.description = "Lint inline # WORKAROUND blocks against WORKAROUNDS.md and check upstream GitHub status";
      };

      ci-verify = {
        type = "app";
        program = lib.getExe self'.packages.ci-verify;
        meta.description = "Run full local CI verification (formatting, workarounds, NixOS hosts, packages) and optionally publish GitHub commit status";
      };
    };
  };
}
