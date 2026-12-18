{
  flake.nixosModules.printing = {
    services.printing.enable = true;

    # Enable mDNS for driverless IPP Everywhere / AirPrint network printer discovery
    services.avahi = {
      enable = true;
      nssmdns4 = true;
      openFirewall = true;
    };
  };
}
