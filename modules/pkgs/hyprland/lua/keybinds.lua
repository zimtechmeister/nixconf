local nix = require("nix")

hl.on("hyprland.start", function()
    hl.exec_cmd(nix.noctalia)             -- TODO: can be started as systemd service but hyprland should then also be started with uwsm
    hl.exec_cmd(nix.vicinae .. " server") -- TODO: can be started as systemd service but hyprland should then also be started with uwsm
end)

local function active_window_address()
    local win = hl.get_active_window()
    return win and win.address or nil
end

local function focus_or_workspace(direction, workspace_delta)
    return function()
        local old_addr = active_window_address()
        hl.dispatch(hl.dsp.layout("focus " .. direction))
        if old_addr == active_window_address() then
            hl.dispatch(hl.dsp.focus({ workspace = workspace_delta, on_current_monitor = true }))
        end
    end
end

local function move_or_workspace(direction, axis, workspace_delta)
    return function()
        local old_win = hl.get_active_window()
        if not old_win or not old_win.at then
            return
        end
        local old_pos = old_win.at[axis]
        hl.dispatch(hl.dsp.window.move({ direction = direction }))
        local new_win = hl.get_active_window()
        if new_win and new_win.at and old_pos == new_win.at[axis] then
            hl.dispatch(hl.dsp.window.move({ workspace = workspace_delta, follow = false }))
        end
    end
end

local focus_down = focus_or_workspace("down", "+1")
local focus_up = focus_or_workspace("up", "-1")
local move_down = move_or_workspace("d", "y", "+1")
local move_up = move_or_workspace("u", "y", "-1")

-- Send with explicit mods to the focused surface by omitting the window target,
-- so universal clipboard shortcuts reach both normal windows and focused
-- layer-shell surfaces (e.g. vicinae). The down/up split works around
-- Hyprland send_shortcut sometimes leaving synthetic key state stuck/repeating.
-- https://github.com/hyprwm/Hyprland/discussions/14099
local function send_shortcut_once(mods, key)
    return function()
        hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "down" }))

        hl.timer(function()
            hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "up" }))
        end, { timeout = 50, type = "oneshot" })
    end
end

local function active_surface_is_terminal()
    -- An exclusive-keyboard layer surface (e.g. launcher) holds keyboard focus
    -- while hl.get_active_window() still points to the underlying window.
    for _, layer in ipairs(hl.get_layers() or {}) do
        if layer.mapped and layer.keyboard_interactivity == 1 then
            return false
        end
    end

    local window = hl.get_active_window()
    if not window then
        return false
    end

    -- Rule-applied tags carry a trailing "*".
    for _, tag in ipairs(window.tags or {}) do
        if tag:gsub("%*$", "") == "terminal" then
            return true
        end
    end

    return false
end

local function universal_clipboard_shortcut(default_mods, default_key, terminal_mods, terminal_key)
    return function()
        if active_surface_is_terminal() then
            send_shortcut_once(terminal_mods, terminal_key)()
        else
            send_shortcut_once(default_mods, default_key)()
        end
    end
end

hl.bind("SUPER + Return", hl.dsp.exec_cmd(nix.ghostty .. " +new-window"))

hl.bind("SUPER + S", hl.dsp.exec_cmd(nix.noctalia .. " msg screenshot-fullscreen"))

hl.bind("SUPER + Space", hl.dsp.exec_cmd(nix.vicinae .. " toggle"))
hl.bind("SUPER + SHIFT + V", hl.dsp.exec_cmd(nix.vicinae .. " vicinae://launch/clipboard/history"), { description = "Clipboard history" })

hl.bind("SUPER + C", universal_clipboard_shortcut("CTRL", "C", "CTRL SHIFT", "C"), { description = "Universal copy" })
hl.bind("SUPER + V", universal_clipboard_shortcut("CTRL", "V", "CTRL SHIFT", "V"), { description = "Universal paste" })

hl.bind("SUPER + SHIFT + N", hl.dsp.exec_cmd(nix.noctalia .. " msg bar-toggle"))
hl.bind("SUPER + SHIFT + M", hl.dsp.exec_cmd(nix.noctalia .. " msg mic-mute"))
-- hl.bind("switch:on:Lid Switch", hl.dsp.exec_cmd(nix.noctalia .. " msg session lock-and-suspend"), { locked = true }) -- managed by systemd-inhibit


hl.bind("SUPER + M", hl.dsp.exit())
hl.bind("SUPER + Q", hl.dsp.window.close())
hl.bind("SUPER + SHIFT + Q", hl.dsp.window.kill())
hl.bind("SUPER + F", hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }))
hl.bind("SUPER + SHIFT + F", hl.dsp.window.fullscreen_state({ internal = -1, client = 2, action = "toggle" }))
hl.bind("SUPER + D", hl.dsp.window.float({ action = "toggle" }))
hl.bind("SUPER + SHIFT + D", hl.dsp.window.pin())

for i = 1, 10 do
    local key = i % 10
    hl.bind("SUPER + " .. key, hl.dsp.focus({ workspace = i, on_current_monitor = true }))
    hl.bind("SUPER + SHIFT + " .. key, hl.dsp.window.move({ workspace = i, follow = false }))
end

hl.bind("SUPER + H", hl.dsp.layout("focus l"))
hl.bind("SUPER + J", focus_down)
hl.bind("SUPER + K", focus_up)
hl.bind("SUPER + L", hl.dsp.layout("focus r"))

hl.bind("SUPER + SHIFT + H", hl.dsp.window.move({ direction = "l" }))
hl.bind("SUPER + SHIFT + J", move_down)
hl.bind("SUPER + SHIFT + K", move_up)
hl.bind("SUPER + SHIFT + L", hl.dsp.window.move({ direction = "r" }))

hl.bind("SUPER + CTRL + H", hl.dsp.layout("colresize -conf"), { repeating = true })
hl.bind("SUPER + CTRL + K", hl.dsp.window.resize({ x = 0, y = -20, relative = true }), { repeating = true })
hl.bind("SUPER + CTRL + J", hl.dsp.window.resize({ x = 0, y = 20, relative = true }), { repeating = true })
hl.bind("SUPER + CTRL + L", hl.dsp.layout("colresize +conf"), { repeating = true })

hl.bind("SUPER + left", hl.dsp.focus({ monitor = "l" }))
hl.bind("SUPER + down", hl.dsp.focus({ monitor = "d" }))
hl.bind("SUPER + up", hl.dsp.focus({ monitor = "u" }))
hl.bind("SUPER + right", hl.dsp.focus({ monitor = "r" }))

hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind("SUPER + mouse:273", hl.dsp.window.resize(), { mouse = true })

hl.gesture({ fingers = 3, direction = "horizontal", scale = 4.0, action = "scroll_move" })
hl.gesture({ fingers = 3, direction = "vertical", scale = 1.0, action = "workspace" })
