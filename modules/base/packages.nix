{self, ...}: {
  flake.nixosModules.base-packages = {pkgs, ...}: let
    sysPkgs = self.packages.${pkgs.stdenv.hostPlatform.system};
  in {
    environment.systemPackages = with pkgs; [
      jujutsu # TODO: module
      curl
      wget
      sysPkgs.nvim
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
      difftastic
      hunk
      tealdeer
      bottom
      lazygit
      gh
      killall
      gzip
      zip
      unzip
      cpio
      ntfs3g
      wireguard-tools
      openconnect
      openvpn
      pass

      yt-dlp
      antigravity-cli
      antigravity-hub
      antigravity-acp
      sysPkgs.t3code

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

    environment.sessionVariables = {
      EDITOR = "nvim";
      VISUAL = "nvim";
    };

    programs.nix-ld = {
      enable = true;
    };
  };
}
