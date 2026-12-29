{
  perSystem = {pkgs, ...}: let
    # WORKAROUND(t3code-env-example): Copy .env.example to .env during postPatch so t3code.unwrapped builds cleanly
    # Upstream: none — nixpkgs t3code.unwrapped build requires .env copied from .env.example
    # Added: 2026-12-29
    # Remove when: Upstream nixpkgs t3code.unwrapped builds without copying .env.example to .env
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
