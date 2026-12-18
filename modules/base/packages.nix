{self, ...}: {
  flake.nixosModules.base-packages = {pkgs, ...}: {
    environment.systemPackages = with pkgs; [
      curl
      wget
      git
      self.packages.${pkgs.stdenv.hostPlatform.system}.nvim
      # self.packages.${pkgs.stdenv.hostPlatform.system}.starship
      vim
      jq
      lsd
      htop
      ripgrep
      less
      man-db
      man-pages
      trash-cli

      fd
      smartmontools
      bat
      bottom
      killall
      gzip
      zip
      unzip
      cpio
      wireguard-tools
    ];
    environment.sessionVariables = {
      EDITOR = "nvim";
      VISUAL = "nvim";
    };
  };

  flake.nixosModules.workstation-packages = {pkgs, ...}: {
    environment.systemPackages = with pkgs; [
      jujutsu # TODO: module
      difftastic
      hunk
      tealdeer
      lazygit
      gh
      ntfs3g
      openconnect
      openvpn
      pass

      yt-dlp
      antigravity-cli
      antigravity-hub
      antigravity-acp
      self.packages.${pkgs.stdenv.hostPlatform.system}.t3code

      # Languages
      openjdk25
      rlwrap

      typst

      gcc
      gnumake
      cmake
      meson

      nodejs
      yarn
      bun

      R

      python3
      pipenv

      rustc
      cargo
    ];

    programs.nix-ld = {
      enable = true;
    };

    virtualisation.docker = {
      enable = true;
      autoPrune.enable = true;
    };
  };
}
