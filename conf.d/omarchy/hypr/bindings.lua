-- Personal Omarchy Hyprland keybinding overrides.
-- Add bindings with o.bind, replace defaults with o.rebind, remove with hl.unbind.
-- Inspect current bindings: `omarchy menu keybindings --print`

local keyboard = require("default.hypr.keyboard")

-- Replace SUPER + SHIFT + / (was: 1Password) with Bitwarden.
o.rebind(
  "SUPER + SHIFT + " .. keyboard.key("SLASH"),
  "Passwords",
  { launch = "bitwarden-desktop", focus = "^[bB]itwarden$" }
)
