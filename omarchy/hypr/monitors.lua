-- Monitor layout. List monitors/modes: hyprctl monitors all
local scale = 1

hl.env("GDK_SCALE", tostring(scale))
hl.monitor({ output = "HDMI-A-1", mode = "1920x1080@60", position = "0x0", scale = scale })
hl.monitor({ output = "eDP-1", mode = "preferred", position = "auto-right", scale = scale })

-- Workspace layout lives in hypr/workspaces.lua (docked: 1-4 external, 5-8
-- laptop; laptop alone: 1-8 laptop).
