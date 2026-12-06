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

-- downloads the core files of one manifest, nil and a message if github's cache is behind
local function download(manifest)
  local files = {}
  for _, path in ipairs(manifest.core) do
    local body = get(path, manifest.commit)
    if hashOf(body) ~= manifest.files[path] then return nil, path end
    files[path] = body
  end
  return files
end

-- github caches the manifest for up to 5 minutes, so right after a change the copy can be old.
-- keep asking until it matches instead of giving up
local raw, manifest, files
for try = 1, 24 do
  raw = get("manifest.json")
  manifest = textutils.unserializeJSON(raw)
  if type(manifest) ~= "table" or type(manifest.core) ~= "table" then error("manifest is broken", 0) end
  local bad
  files, bad = download(manifest)
  if files then break end
  if try == 24 then error(bad .. ": github still sends an old copy, try again later", 0) end
  print(("github's cache is behind (%s), retrying in 15s (%d/24)"):format(bad, try))
  sleep(15)
end

-- keep a startup that is not ours
if fs.exists("/startup.lua") and not fs.exists("/waiste/boot.lua") then
  if fs.exists("/startup.old.lua") then fs.delete("/startup.old.lua") end
  fs.move("/startup.lua", "/startup.old.lua")
  print("old startup.lua moved to startup.old.lua")
end

local state = { files = {} }
for _, path in ipairs(manifest.core) do
  save("/" .. path, files[path])
  state.files[path] = manifest.files[path]
  print("  " .. path)
end
save("/waiste/state", textutils.serialize(state))
save("/waiste/manifest.json", raw)

print("done, rebooting")
sleep(1)
os.reboot()
