-- Monitor layout. List monitors/modes: hyprctl monitors all
local home = os.getenv("HOME")
local scale = 1

hl.env("GDK_SCALE", tostring(scale))
hl.monitor({ output = "HDMI-A-1", mode = "1920x1080@60", position = "0x0", scale = scale })
-- Custom ICC lifts shadows on the internal panel to better match the external
-- monitor: gamma 2.30, lift 0.030, 6500K, neutral tint.
hl.monitor({
  output = "eDP-1",
  mode = "preferred",
  position = "auto-right",
  scale = scale,
  icc = home .. "/.config/hypr/icc/latitude-5420-edp1.icc",
})

-- Workspace layout lives in hypr/workspaces.lua (docked: 1-4 external, 5-8
-- laptop; laptop alone: 1-8 laptop).
