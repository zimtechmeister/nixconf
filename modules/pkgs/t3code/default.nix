{
  perSystem = {pkgs, ...}: let
    # WORKAROUND(t3code-env-example): Copy .env.example to .env during postPatch so t3code.unwrapped enables T3 Connect
    # Upstream: https://github.com/NixOS/nixpkgs/pull/609626
    # Added: 2026-12-29
    # Remove when: Upstream nixpkgs t3code.unwrapped copies .env.example to .env by default for T3 Connect
    t3codeUnwrapped = pkgs.t3code.unwrapped.overrideAttrs (old: {
      postPatch =
        (old.postPatch or "")
        + ''
          cp .env.example .env
        '';
    });
  in {
    packages.t3code = pkgs.t3code.override {
      t3code-unwrapped = t3codeUnwrapped;
      t3code-resource-monitor = pkgs.t3code.resourceMonitor;
      enableCodex = false;
      enableJujutsu = true;
    };
  };
}
