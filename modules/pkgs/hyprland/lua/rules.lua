hl.window_rule({
    match = { title = "Select what to share" },
    float = true,
    center = true,
    size = { 600, 500 },
})

hl.window_rule({
    name = "xwayland-popup-noblur",
    match = {
        xwayland = true,
        float = true,
        title = "^$",
    },
    no_blur = true,
})

hl.window_rule({
    name = "terminal-tag",
    match = {
        class = "^(Alacritty|kitty|com\\.mitchellh\\.ghostty|foot|org\\.codeberg\\.dnkl\\.foot|wezterm|org\\.wezfurlong\\.wezterm)$",
    },
    tag = "+terminal",
})
