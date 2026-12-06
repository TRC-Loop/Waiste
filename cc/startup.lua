-- waiste launcher, installed as /startup.lua. everything else lives in /waiste and updates itself
shell.setPath(shell.path() .. ":/waiste/bin")
if fs.exists("/waiste/boot.lua") then
  shell.run("/waiste/boot.lua")
else
  printError("waiste is not installed, run:")
  print("wget run https://raw.githubusercontent.com/TRC-Loop/Waiste/main/cc/install.lua")
end
