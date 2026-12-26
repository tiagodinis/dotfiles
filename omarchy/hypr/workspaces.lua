-- Global workspace layout for laptop + external monitor(s).
--
-- Docked (laptop panel + at least one external):
--   workspaces 1-4 -> the biggest external monitor (by pixel area)
--   workspaces 5-8 -> the laptop panel (5-6 are the usual ones, 7-8 spare)
-- Laptop panel alone:
--   workspaces 1-8 -> the laptop panel
-- External only:
--   one external: 1-8 on it; several: 1-4 on the biggest, 5-8 on the second
--
-- Monitors are matched by role, never by connector name or model: the laptop
-- panel is any eDP/LVDS/DSI connector and external monitors are everything
-- else, so swapping in a different external monitor keeps the same scheme.
--
-- This replaces Omarchy's default.hypr.monitor-workspaces (per-monitor blocks
-- of ten). hyprland.lua loads it in its place.

require("default.hypr.helpers")
local paths = require("default.hypr.paths")

local M = {}

local WORKSPACES = 8
local DOCKED_EXTERNAL = { 1, 2, 3, 4 }
local DOCKED_INTERNAL = { 5, 6, 7, 8 }

local function is_internal(monitor)
  return monitor.name:match("^eDP") or monitor.name:match("^LVDS") or monitor.name:match("^DSI")
end

local function connected()
  local monitors = {}
  for _, monitor in ipairs(hl.get_monitors()) do
    if not monitor.is_mirror and monitor.name ~= nil then
      monitors[#monitors + 1] = monitor
    end
  end
  return monitors
end

local function pixel_area(monitor)
  return (monitor.width or 0) * (monitor.height or 0)
end

local function external_rank(left, right)
  local area_left, area_right = pixel_area(left), pixel_area(right)
  if area_left ~= area_right then
    return area_left > area_right
  end
  return left.id < right.id
end

-- workspace number -> monitor object that owns it
local function owners_for(monitors)
  local internal, externals = nil, {}
  for _, monitor in ipairs(monitors) do
    if is_internal(monitor) then
      if not internal or monitor.id < internal.id then
        internal = monitor
      end
    else
      externals[#externals + 1] = monitor
    end
  end
  table.sort(externals, external_rank)

  local owners = {}
  local function give(monitor, ids)
    for _, id in ipairs(ids) do
      owners[id] = monitor
    end
  end

  if internal and #externals > 0 then
    give(externals[1], DOCKED_EXTERNAL)
    give(internal, DOCKED_INTERNAL)
  elseif internal then
    local ids = {}
    for id = 1, WORKSPACES do
      ids[#ids + 1] = id
    end
    give(internal, ids)
  elseif #externals == 1 then
    local ids = {}
    for id = 1, WORKSPACES do
      ids[#ids + 1] = id
    end
    give(externals[1], ids)
  elseif #externals > 1 then
    give(externals[1], DOCKED_EXTERNAL)
    give(externals[2], DOCKED_INTERNAL)
  end

  return owners
end

local function current_owners()
  return owners_for(connected())
end

-- Workspace rules for this config load. Hyprland reloads the config when
-- monitors change, so these always match the monitors plugged in right now.
for id = 1, WORKSPACES do
  local owner = current_owners()[id]
  if owner then
    hl.workspace_rule({ workspace = tostring(id), monitor = owner.name })
  end
end

-- Identity of each connected monitor for the display panel's per-monitor
-- settings (mode, scale, position, rotation), keyed by connector.
local STATE_FILE = paths.state_home .. "/omarchy/monitors/workspaces"

local function description_of(monitor)
  if monitor.description and monitor.description ~= "" then
    return monitor.description
  end
  return monitor.name
end

function M.identities()
  local saved = {}
  local file = io.open(STATE_FILE, "r")
  if file then
    for line in file:lines() do
      local _, connector, identity = line:match("^(%d+)\t([^\t]*)\t(.+)$")
      if connector and connector ~= "" and identity then
        saved[connector] = identity
      end
    end
    file:close()
  end

  local monitors = connected()
  local identities, taken = {}, {}

  -- Keep the identity already recorded for a connector when it still matches,
  -- so pairs of identical monitors keep their own settings.
  for _, monitor in ipairs(monitors) do
    local identity = saved[monitor.name]
    if identity and not taken[identity] and identity:gsub(" #%d+$", "") == description_of(monitor) then
      identities[monitor.name] = identity
      taken[identity] = true
    end
  end

  local ordered = {}
  for _, monitor in ipairs(monitors) do
    ordered[#ordered + 1] = monitor
  end
  table.sort(ordered, function(left, right) return left.name < right.name end)

  for _, monitor in ipairs(ordered) do
    if not identities[monitor.name] then
      local description = description_of(monitor)
      local identity, count = description, 1
      while taken[identity] do
        count = count + 1
        identity = description .. " #" .. count
      end
      identities[monitor.name] = identity
      taken[identity] = true
    end
  end

  return identities
end

local function regular(workspace)
  return workspace and not workspace.special and workspace.id and workspace.id > 0
end

local function show(monitor, id)
  local workspace = hl.get_workspace(id)

  if workspace and workspace.monitor and workspace.monitor.name ~= monitor.name then
    hl.dispatch(hl.dsp.workspace.move({ workspace = tostring(id), monitor = monitor.name }))
    workspace = hl.get_workspace(id)
  end

  if workspace then
    monitor:set_workspace({ workspace = workspace.name })
  else
    hl.dispatch(hl.dsp.focus({ monitor = monitor.name }))
    hl.dispatch(hl.dsp.focus({ workspace = tostring(id) }))
  end
end

-- Lowest workspace of this monitor's own already on it, else its first one.
local function home(monitor, owners)
  local best = nil
  for _, workspace in ipairs(hl.get_workspaces()) do
    if regular(workspace) and owners[workspace.id] and owners[workspace.id].name == monitor.name
        and workspace.monitor and workspace.monitor.name == monitor.name then
      if not best or workspace.id < best then
        best = workspace.id
      end
    end
  end
  if best then
    return best
  end
  for id = 1, WORKSPACES do
    if owners[id] and owners[id].name == monitor.name then
      return id
    end
  end
end

-- Put every workspace on the monitor that owns its number, and every monitor
-- on one of its own workspaces. `gone` names a monitor being removed.
function M.reconcile(gone)
  local monitors = {}
  for _, monitor in ipairs(connected()) do
    if monitor.name ~= gone then
      monitors[#monitors + 1] = monitor
    end
  end
  if #monitors == 0 then
    return
  end

  local owners = owners_for(monitors)
  local focused_window = hl.get_active_window()
  local focused_monitor = hl.get_active_monitor()
  local focused_name = focused_monitor and focused_monitor.name
  local changed = false

  for _, workspace in ipairs(hl.get_workspaces()) do
    if regular(workspace) and workspace.monitor then
      local owner = owners[workspace.id]
      if owner and workspace.monitor.name ~= owner.name then
        hl.dispatch(hl.dsp.workspace.move({ workspace = tostring(workspace.id), monitor = owner.name }))
        changed = true
      end
    end
  end

  for _, monitor in ipairs(monitors) do
    local current = hl.get_monitor(monitor.name) or monitor
    local active = current.active_workspace
    local owner = regular(active) and owners[active.id] or nil
    local own = owner and owner.name == current.name
    local guest = regular(active) and not owner and (active.windows or 0) > 0

    if not own and not guest then
      local target = home(current, owners)
      if target then
        show(current, target)
        changed = true
      end
    end
  end

  if changed then
    if focused_window and hl.get_window("address:" .. focused_window.address) then
      hl.dispatch(hl.dsp.focus({ window = "address:" .. focused_window.address }))
    elseif focused_name and focused_name ~= gone and hl.get_monitor(focused_name) then
      hl.dispatch(hl.dsp.focus({ monitor = focused_name }))
    end
  end
end

-- Bind actions return functions for hl.dispatch, so bindings and the keybind
-- menu can call them.
local function action(fn, expression)
  o.bind_expressions[fn] = expression
  return fn
end

-- Focus workspace `slot` (1-8) on whichever monitor owns it.
function M.focus(slot, monitor_name)
  return action(function()
    local id = tonumber(slot)
    if not id then
      return
    end

    local owner = current_owners()[id]
    local workspace = hl.get_workspace(id)

    if owner then
      if workspace and workspace.monitor and workspace.monitor.name ~= owner.name then
        hl.dispatch(hl.dsp.workspace.move({ workspace = tostring(id), monitor = owner.name }))
      elseif not workspace then
        hl.dispatch(hl.dsp.focus({ monitor = owner.name }))
      end
    end

    hl.dispatch(hl.dsp.focus({ workspace = tostring(id) }))
  end, "o.workspaces.focus(" .. tostring(slot) .. ")")
end

-- Move the active window to workspace `slot`, following unless follow is false.
function M.move_window(slot, follow)
  return action(function()
    local id = tonumber(slot)
    local window = hl.get_active_window()
    if not id or not window then
      return
    end

    hl.dispatch(hl.dsp.window.move({
      workspace = tostring(id),
      follow = follow ~= false,
      window = "address:" .. window.address,
    }))
  end, "o.workspaces.move_window(" .. tostring(slot) .. (follow == false and ", false" or "") .. ")")
end

-- Move the active workspace to the monitor in a direction.
function M.move_to_monitor(direction)
  return action(function()
    local target = hl.get_monitor(direction)
    if not target then
      return
    end
    hl.dispatch(hl.dsp.workspace.move({ monitor = target.name }))
  end, "o.workspaces.move_to_monitor(" .. string.format("%q", direction) .. ")")
end

-- Move the active window to the monitor in a direction.
function M.move_window_to_monitor(direction)
  return action(function()
    local target = hl.get_monitor(direction)
    if target then
      hl.dispatch(hl.dsp.window.move({ monitor = target.name }))
    end
  end, "o.workspaces.move_window_to_monitor(" .. string.format("%q", direction) .. ")")
end

hl.on("hyprland.start", function()
  M.reconcile()
end)

hl.on("config.reloaded", function()
  M.reconcile()
end)

hl.on("monitor.added", function()
  M.reconcile()
end)

hl.on("monitor.removed", function(monitor)
  local name = monitor and monitor.name
  hl.timer(function()
    M.reconcile(name)
  end, { type = "oneshot", timeout = 1 })
end)

o.workspaces = M

return M
