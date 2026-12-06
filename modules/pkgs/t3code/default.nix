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
    packages.t3code =
      (pkgs.t3code.override {
        t3code-unwrapped = t3codeUnwrapped;
        t3code-resource-monitor = pkgs.t3code.resourceMonitor;
      }).overrideAttrs (old: {
        buildCommand =
          builtins.replaceStrings
          [''wrapProgram "$program"'']
          [''wrapProgram "$program" --set-default T3CODE_DESKTOP_LAUNCHER_PATH /run/current-system/sw/bin/t3code-desktop'']
          old.buildCommand;
      });
  };
}
