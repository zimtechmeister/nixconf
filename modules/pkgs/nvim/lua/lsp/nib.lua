return {
    cmd = { 'nib', 'lsp' },
    filetypes = { 'nix' },
    root_markers = { '.nib.toml', '.nib', 'flake.nix', '.git' },
    settings = {
        nib = {
            configuration = {
                format = {
                    command = 'alejandra',
                },
            },
            configurationPreference = 'filesystemFirst',
        },
    },
}
