{
  perSystem = {
    pkgs,
    lib,
    ...
  }: {
    formatter = pkgs.writeShellScriptBin "alejandra" ''
      exec ${lib.getExe pkgs.alejandra} --exclude .tack --exclude ./.tack --exclude "$PWD/.tack" "$@"
    '';
  };
}
