{inputs, ...}: {
  flake.nixosModules.hjem = {
    imports = [
      inputs.hjem.nixosModules.default
    ];

    hjem = {
      clobberByDefault = true;
      users.tim.enable = true;
    };
  };
}
