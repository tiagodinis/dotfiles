-- Main Hyprland config. Omarchy defaults first, then personal overrides.
-- Docs: https://wiki.hypr.land/Configuring/Start/

dofile((os.getenv("OMARCHY_PATH") or "/usr/share/omarchy") .. "/default/hypr/bootstrap.lua")

-- Uncomment to drop Omarchy's default bindings, or just the preinstalled apps':
-- omarchy_default_bindings = false
-- omarchy_preinstalled_bindings = false
-- Custom global workspace scheme (replaces Omarchy's per-monitor blocks of
-- ten): 1-4 external, 5-8 laptop when docked; 1-8 laptop when alone.
package.loaded["default.hypr.monitor-workspaces"] = require("hypr.workspaces")

require("default.hypr.omarchy")

require("hypr.monitors")
require("hypr.input")
require("hypr.bindings")
require("hypr.looknfeel")
require("hypr.autostart")
require("default.hypr.toggles")

-- Personal PATH override (screensaver effect pinning); must load last.
require("hypr.envs")
