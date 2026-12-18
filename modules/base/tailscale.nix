{
  flake.nixosModules.tailscale = {lib, ...}: {
    services.tailscale = {
      enable = true;
      openFirewall = true;
    };

    # Required for Tailscale WireGuard return-path routing on hosts with strict rpfilter.
    networking.firewall.checkReversePath = lib.mkDefault "loose";
  };
}
