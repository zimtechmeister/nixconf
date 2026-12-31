{
  pkgs,
  inputs,
  ...
}: let
  nibPkg = inputs.nib.packages.${pkgs.stdenv.hostPlatform.system}.default;

  # Define plugins and extra packages
  plugins = with pkgs.vimPlugins; [
    nvim-lspconfig
    nvim-treesitter.withAllGrammars
    fff-nvim
    arrow-nvim
    nvim-scrollbar
    gitsigns-nvim
    markdown-preview-nvim
    # folke
    snacks-nvim
    which-key-nvim
    todo-comments-nvim
    flash-nvim
    # mini
    mini-ai
    mini-comment
    mini-pairs
    mini-surround
    mini-files
    mini-icons
    mini-cursorword
    mini-hipatterns
    mini-cmdline

    # colorschemes
    gruvbox-nvim
    lackluster-nvim
    oxocarbon-nvim
  ];

  extraPackages = with pkgs; [
    # --- language servers(lsp), etc. ---
    lua-language-server
    jdt-language-server # java
    clang-tools # c/c++
    nibPkg # nix
    alejandra # nix formatter
    tinymist # typst

    # --- language specific tools ---
    # rust
    rustc
    cargo
    clippy
    rustfmt

    # --- Dependencies ---
    ripgrep
    fd
    git

    # Snacks picker
    sqlite
    inotify-tools
  ];

  # Replicate the project's robust plugin directory structure
  # This avoids manual runtimepath management in Lua
  packDir = pkgs.linkFarm "nvim-pack-dir" (map (plugin: {
      name = "pack/nvim/start/${pkgs.lib.getName plugin}";
      path = plugin;
    })
    plugins);
in
  pkgs.symlinkJoin {
    name = "nvim";
    paths = [pkgs.neovim] ++ extraPackages;
    meta.mainProgram = "nvim";

    nativeBuildInputs = [pkgs.makeWrapper];

    postBuild = ''
      # Wrap the binary in-place in our new environment
      wrapProgram "$out/bin/nvim" \
        --add-flags '-u ${./lua}/init.lua' \
        --add-flags "--cmd 'set packpath^=${packDir} | set runtimepath^=${./lua}'" \
        --suffix PATH : "$out/bin"
    '';
  }
