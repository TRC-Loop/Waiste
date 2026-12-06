-- one time installer, run on any computer:
--   wget run https://raw.githubusercontent.com/TRC-Loop/Waiste/main/cc/install.lua
-- installs the runtime, asks for the 5 letter code on the next start, updates itself after that
local BASE = "https://raw.githubusercontent.com/TRC-Loop/Waiste/main/cc/"

if not http then error("http is disabled in the CC config", 0) end

local function get(path, commit)
  -- files come from the commit the manifest was built from: they always match its hashes
  local url = commit and BASE:gsub("/main/cc/$", "/" .. commit .. "/cc/") .. path or BASE .. path .. "?t=" .. os.epoch("utc")
  local res, err = http.get(url, nil, true)
  if not res then error(path .. ": " .. tostring(err), 0) end
  local body = res.readAll()
  res.close()
  return body
end

-- same as waiste/lib/hash.lua
local function hashOf(text)
  local h = 0
  for i = 1, #text do h = (h * 257 + text:byte(i)) % 2147483647 end
  return ("%08x-%d"):format(h, #text)
end

local function save(path, text)
  local file = assert(fs.open(path, "wb"))
  file.write(text)
  file.close()
end

print("installing waiste...")
local raw = get("manifest.json")
local manifest = textutils.unserializeJSON(raw)
if type(manifest) ~= "table" or type(manifest.core) ~= "table" then error("manifest is broken", 0) end

-- keep a startup that is not ours
if fs.exists("/startup.lua") and not fs.exists("/waiste/boot.lua") then
  if fs.exists("/startup.old.lua") then fs.delete("/startup.old.lua") end
  fs.move("/startup.lua", "/startup.old.lua")
  print("old startup.lua moved to startup.old.lua")
end

local state = { files = {} }
for _, path in ipairs(manifest.core) do
  local body = get(path, manifest.commit)
  if hashOf(body) ~= manifest.files[path] then error(path .. ": github sent an old copy, try again in a minute", 0) end
  save("/" .. path, body)
  state.files[path] = manifest.files[path]
  print("  " .. path)
end
save("/waiste/state", textutils.serialize(state))
save("/waiste/manifest.json", raw)

print("done, rebooting")
sleep(1)
os.reboot()
