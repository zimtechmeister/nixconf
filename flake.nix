{
  outputs = {self, ...} @ args: let
    inputs =
      ((import ./.tack) {
        overrides = args.tackOverrides or {};
      })
      // {inherit self;};
  in
    inputs.flake-parts.lib.mkFlake {inherit inputs;} {
      systems = ["x86_64-linux"];
      imports = [
        inputs.disko.flakeModules.default
        (inputs.import-tree ./modules)
      ];
    };
}
