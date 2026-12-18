{pkgs, ...}: let
  # Define plugins and extra packages
  plugins = with pkgs.vimPlugins; [
    nvim-lspconfig
    nvim-treesitter.withAllGrammars
    fff-nvim
    arrow-nvim # optional
    nvim-scrollbar # optional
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
    # vim-moonfly-colors
    # vague-nvim
    # catppuccin-nvim
    # tokyonight-nvim
    # everforest # sainnhe's version
    # (pkgs.vimUtils.buildVimPlugin {
    #   name = "everforest-nvim";
    #   src = pkgs.fetchFromGitHub {
    #     owner = "neanias";
    #     repo = "everforest-nvim";
    #     rev = "main";
    #     hash = "sha256-q3rwQjC/462W6b8NLyBVZdWNVacfHlBBCoGQzaMAWoo=";
    #   };
    # })

    # gruvbox-material # sainnhe's version
    # gruvbox-material-nvim
  ];

  extraPackages = with pkgs; [
    # --- language servers(lsp), etc. ---
    lua-language-server
    jdt-language-server # java
    clang-tools # c/c++
    nixd # nix
    alejandra # nix formatter
    tinymist # typst

    # --- language specific tools ---
    # rust
    rustc
    cargo
    clippy
    rustfmt

    gdb

    # --- Dependencies ---
    ripgrep
    fd
    git

    # Snacks image
    ghostscript
    mermaid-cli
    # Snacks picker
    sqlite
    inotify-tools

    # sidekick
    lsof
  ];

  luaConfig = pkgs.lib.fileset.toSource {
    root = ./lua;
    fileset = pkgs.lib.fileset.fileFilter (file: !pkgs.lib.hasSuffix ".disabled" file.name) ./lua;
  };

  # Replicate the project's robust plugin directory structure
  # This avoids manual runtimepath management in Lua
  packDir = pkgs.linkFarm "nvim-pack-dir" (map (plugin: {
      name = "pack/nvim/start/${pkgs.lib.getName plugin}";
      path = plugin;
    })
    plugins);
  # Create a self-contained environment using symlinkJoin
  # This is cleaner than buildEnv + manual 'rm bin/nvim'
in
  pkgs.symlinkJoin {
    name = "nvim";
    paths = [pkgs.neovim] ++ extraPackages;
    # paths = [inputs.neovim-nightly-overlay.packages.${pkgs.stdenv.hostPlatform.system}.default] ++ extraPackages;
    meta.mainProgram = "nvim";

    nativeBuildInputs = [pkgs.makeWrapper];

    postBuild = ''
      # Wrap the binary in-place in our new environment
      wrapProgram "$out/bin/nvim" \
        --add-flags '-u ${luaConfig}/init.lua' \
        --add-flags "--cmd 'set packpath^=${packDir} | set runtimepath^=${luaConfig}'" \
        --suffix PATH : "$out/bin"
    '';
  }
