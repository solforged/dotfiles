-- Extra Omarchy autostart processes (loaded after default.hypr.omarchy).

-- Start Bitwarden Desktop in the background for password lookup
-- (enable "Start to tray" in Bitwarden).
if o.cmd_present("bitwarden") then
  o.launch_on_start("bitwarden")
elseif o.cmd_present("bitwarden-desktop") then
  o.launch_on_start("bitwarden-desktop")
end
