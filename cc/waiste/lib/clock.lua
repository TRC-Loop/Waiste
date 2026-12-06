-- os.date with the optional waiste.utcOffset setting
local config = require("config")

local M = {}

function M.date(format)
  local offset = config.get("waiste.utcOffset")
  if not offset then return os.date(format) end
  local seconds = math.floor(os.epoch("utc") / 1000 + offset * 3600)
  return os.date("!" .. format, seconds)
end

function M.nowMs()
  return os.epoch("utc")
end

-- "3d 4h", "2h 13m", "5m", "42s"
function M.duration(seconds)
  seconds = math.max(0, math.floor(seconds))
  local d, h, m = math.floor(seconds / 86400), math.floor(seconds / 3600) % 24, math.floor(seconds / 60) % 60
  if d > 0 then return ("%dd %dh"):format(d, h) end
  if h > 0 then return ("%dh %dm"):format(h, m) end
  if m > 0 then return ("%dm"):format(m) end
  return ("%ds"):format(seconds)
end

return M
