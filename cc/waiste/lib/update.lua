-- keeps this computer's files in step with cc/manifest.json on github
local config = require("config")
local hash = require("hash")

local M = {}

M.STATE = "/waiste/state"
M.MANIFEST = "/waiste/manifest.json"
M.URL_CODE = "URL"                 -- code for "run a script from a link"
M.CUSTOM = "waiste/custom.lua"     -- where that script is kept

local function readFile(path)
  if not fs.exists(path) then return nil end
  local file = fs.open(path, "rb")
  local text = file.readAll()
  file.close()
  return text
end

local function writeFile(path, text)
  local file, err = fs.open(path, "wb")
  if not file then error(path .. ": " .. tostring(err), 0) end
  file.write(text)
  file.close()
end

function M.baseUrl()
  return ("https://raw.githubusercontent.com/%s/%s/cc/"):format(config.get("waiste.repo"), config.get("waiste.ref"))
end

-- http.get matches its answer by url: two programs fetching the same url at the same time get
-- the same handle, one closes it and the other crashes ("attempt to use a closed file").
-- every request gets its own url, and a broken read is an error, never a crash
local requests = 0
local function get(url)
  if not http then return nil, "http is disabled in the CC config" end
  requests = requests + 1
  local unique = ("%s%sn=%d-%d-%d"):format(url, url:find("?", 1, true) and "&" or "?", os.getComputerID(), os.epoch("utc"), requests)
  local ok, res, err = pcall(http.get, unique, nil, true)
  if not ok then return nil, tostring(res) end
  if not res then return nil, err end
  local readOk, body = pcall(res.readAll)
  pcall(res.close)
  if not readOk then return nil, tostring(body) end
  return body
end

-- the manifest comes from the branch
local function fetch(path)
  return get(M.baseUrl() .. path)
end

-- every other file comes from the commit the manifest was built from. those never change, so
-- the files always match the manifest, even right after a push while github's cache is old
function M.fileUrl(manifest, path)
  if manifest and manifest.commit then
    return ("https://raw.githubusercontent.com/%s/%s/cc/%s"):format(config.get("waiste.repo"), manifest.commit, path)
  end
  return M.baseUrl() .. path
end

function M.fetchFile(manifest, path)
  return get(M.fileUrl(manifest, path))
end

local function parseManifest(text)
  local manifest = text and textutils.unserializeJSON(text)
  if type(manifest) ~= "table" or type(manifest.files) ~= "table" or type(manifest.roles) ~= "table" then
    return nil
  end
  return manifest
end

function M.localManifest()
  return parseManifest(readFile(M.MANIFEST))
end

function M.fetchManifest()
  local body, err = fetch("manifest.json")
  if not body then return nil, err end
  local manifest = parseManifest(body)
  if not manifest then return nil, "manifest is broken" end
  return manifest, body
end

-- core files plus the files of one role
function M.filesFor(manifest, code)
  local list, seen = {}, {}
  local function add(path)
    if path and not seen[path] then
      seen[path] = true
      list[#list + 1] = path
    end
  end
  for _, path in ipairs(manifest.core) do add(path) end
  local role = code and manifest.roles[code]
  if role then
    for _, path in ipairs(role.files or {}) do add(path) end
    add(role.main)
  end
  -- apps from the store (pocket OS): kept up to date like everything else
  for name in (config.get("waiste.apps") or ""):gmatch("[^,%s]+") do
    local app = manifest.apps and manifest.apps[name]
    if app then add(app.main) end
  end
  return list
end

function M.loadState()
  local state = textutils.unserialize(readFile(M.STATE) or "")
  if type(state) ~= "table" or type(state.files) ~= "table" then state = { files = {} } end
  return state
end

local function discard(staged)
  for _, path in ipairs(staged) do
    if fs.exists("/" .. path .. ".new") then fs.delete("/" .. path .. ".new") end
  end
end

local function download(manifest, wanted, state, staged)
  for _, path in ipairs(wanted) do
    local want = manifest.files[path]
    if not want then error("manifest has no hash for " .. path, 0) end
    if state.files[path] ~= want or not fs.exists("/" .. path) then
      local body, err = M.fetchFile(manifest, path)
      if not body then error(path .. ": " .. tostring(err), 0) end
      if hash.of(body) ~= want then error(path .. ": github sent an old copy, retrying later", 0) end
      writeFile("/" .. path .. ".new", body)
      staged[#staged + 1] = path
    end
  end
end

-- downloads everything that changed, installs it only if every download worked
-- returns the number of changed files, or nil and an error
function M.sync(code)
  local manifest, raw = M.fetchManifest()
  if not manifest then return nil, raw end
  if code == M.URL_CODE then code = nil end
  if code and not manifest.roles[code] then return nil, "unknown code " .. code end

  local state = M.loadState()
  local wanted = M.filesFor(manifest, code)
  local staged = {}
  local ok, err = pcall(download, manifest, wanted, state, staged)
  if not ok then
    discard(staged)
    return nil, err
  end

  for _, path in ipairs(staged) do
    local target = "/" .. path
    if fs.exists(target) then fs.delete(target) end
    fs.move(target .. ".new", target)
    state.files[path] = manifest.files[path]
  end

  -- files of a previous code are removed, everything else on the computer is left alone
  local keep = {}
  for _, path in ipairs(wanted) do keep[path] = true end
  local removed = 0
  for path in pairs(state.files) do
    if not keep[path] then
      if fs.exists("/" .. path) then fs.delete("/" .. path) end
      state.files[path] = nil
      removed = removed + 1
    end
  end

  writeFile(M.STATE, textutils.serialize(state))
  writeFile(M.MANIFEST, raw)
  return #staged + removed, manifest
end

-- scripts from any link

-- turns page links into links to the plain file
function M.normalizeUrl(url)
  url = (url or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if not url:match("^https?://") then url = "https://" .. url end
  local paste = url:match("^https?://pastebin%.com/(%w+)$")
  if paste then return "https://pastebin.com/raw/" .. paste end
  local user, repo, rest = url:match("^https?://github%.com/([^/]+)/([^/]+)/blob/(.+)$")
  if user then return ("https://raw.githubusercontent.com/%s/%s/%s"):format(user, repo, rest) end
  return url
end

function M.fetchUrl(url)
  local body, err = get(url)
  if not body then return nil, err end
  if not body or body == "" then return nil, "the link returned nothing" end
  local ok, loadErr = load(body, "=" .. url)
  if not ok then return nil, "not a lua script: " .. tostring(loadErr) end
  return body
end

-- downloads the script behind the link, replaces the installed one if it changed
-- returns 1 (changed), 0 (same), or nil and an error
function M.syncUrl(url)
  local body, err = M.fetchUrl(url)
  if not body then return nil, err end
  if readFile("/" .. M.CUSTOM) == body then return 0 end
  writeFile("/" .. M.CUSTOM, body)
  return 1
end

function M.urlRole(url)
  local host = (url or ""):match("^https?://([^/]+)") or "a link"
  return { name = "custom", title = "Script from " .. host, main = M.CUSTOM, quiet = true }
end

return M
