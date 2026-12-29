{
  flake.nixosModules.git = {lib, ...}: {
    programs.git = {
      enable = true;
      config = {
        user = {
          name = lib.mkDefault "Tim Zechmeister";
          email = lib.mkDefault "tim.zechmeister03@gmail.com";
        };
      };
    };
  };
}
