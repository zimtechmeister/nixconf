{
  perSystem = {pkgs, ...}: let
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
