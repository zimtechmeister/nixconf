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
