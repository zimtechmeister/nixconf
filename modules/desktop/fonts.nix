{self, ...}: {
  flake.nixosModules.fonts = {pkgs, ...}: {
    fonts.fontconfig = {
      enable = true;
      defaultFonts = {
        monospace = [self.theme.fonts.monospace.name];
        sansSerif = [self.theme.fonts.sansSerif.name];
        serif = [self.theme.fonts.serif.name];
        emoji = [self.theme.fonts.emoji.name];
      };
    };
    fonts.packages = with pkgs; [
      nerd-fonts.symbols-only
      maple-mono.NF
      monocraft
      nerd-fonts.terminess-ttf
      nerd-fonts.fira-code
      nerd-fonts.geist-mono
      nerd-fonts.jetbrains-mono

      geist-font

      noto-fonts
      noto-fonts-color-emoji
      noto-fonts-cjk-sans
      google-fonts
    ];
  };
}
