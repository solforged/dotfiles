-- Extra Omarchy autostart processes (loaded after default.hypr.omarchy).

-- Keep Bitwarden Desktop running in the background for fast password lookup
-- (enable "Start to tray" in Bitwarden; SSH now uses native ssh-tpm-agent).
if o.cmd_present("bitwarden") then
  o.launch_on_start("bitwarden")
elseif o.cmd_present("bitwarden-desktop") then
  o.launch_on_start("bitwarden-desktop")
end
