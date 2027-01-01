-- Extra Omarchy autostart processes (loaded after default.hypr.omarchy).

-- Keep Bitwarden Desktop running in the background so ~/.bitwarden-ssh-agent.sock
-- stays ready for SSH and Git commit signing (enable "Start to tray" in Bitwarden).
if o.cmd_present("bitwarden") then
  o.launch_on_start("bitwarden")
elseif o.cmd_present("bitwarden-desktop") then
  o.launch_on_start("bitwarden-desktop")
end
