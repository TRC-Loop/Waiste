-- small content hash, the same as tools/manifest.py
-- only used to spot changed files and stale downloads, not for security
local M = {}

local MOD = 2147483647

function M.of(text)
  local h = 0
  local len = #text
  for i = 1, len, 64 do
    local bytes = { text:byte(i, math.min(i + 63, len)) }
    for j = 1, #bytes do h = (h * 257 + bytes[j]) % MOD end
  end
  return ("%08x-%d"):format(h, len)
end

return M
