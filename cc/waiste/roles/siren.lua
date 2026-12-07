-- air raid style siren, generated live and looped
-- set waiste.siren.side to only sound while that side has a redstone signal
local config = require("config")
local net = require("net")

-- a CC: Infrastructure advanced speaker if there is one (clearer, longer range), else CC's speaker
local speaker = require("infra").speaker() or error("no speaker attached", 0)

local CONFIG = {
  lowHz = 450,          -- bottom of the sweep
  highHz = 1250,        -- top of the sweep
  sweepSeconds = 2.5,   -- one way, low to high
  amplitude = 110,      -- -128 to 127
  harmonic = 0.25,      -- adds some grit so it sounds less like a pure beep
  volume = 3.0,         -- speaker volume, max 3.0
  chunkSeconds = 0.1,
  sampleRate = 48000,
}

local TWO_PI = 2 * math.pi
local phase = 0
local sweepTime = 0
local side = config.get("waiste.siren.side")

-- frequency at a point in the sweep, eased so it lingers at the top and bottom
local function frequencyAt(t)
  local cycle = (t % (CONFIG.sweepSeconds * 2)) / CONFIG.sweepSeconds
  local x = cycle <= 1 and cycle or 2 - cycle
  local eased = (1 - math.cos(x * math.pi)) / 2
  return CONFIG.lowHz + (CONFIG.highHz - CONFIG.lowHz) * eased
end

local function clamp(v)
  return math.max(-128, math.min(127, math.floor(v)))
end

-- builds the next chunk, keeping the phase continuous so there are no clicks
local function nextChunk()
  local samples = math.floor(CONFIG.sampleRate * CONFIG.chunkSeconds)
  local step = 1 / CONFIG.sampleRate
  local buffer = {}
  for i = 1, samples do
    phase = (phase + TWO_PI * frequencyAt(sweepTime) * step) % TWO_PI
    sweepTime = sweepTime + step
    local wave = math.sin(phase) + CONFIG.harmonic * math.sin(phase * 3)
    buffer[i] = clamp(wave / (1 + CONFIG.harmonic) * CONFIG.amplitude)
  end
  return buffer
end

-- on / off from TRMNL, auto follows the redstone side (or is always on without one)
local function enabled()
  local mode = config.get("waiste.siren.mode")
  if mode == "on" then return true end
  if mode == "off" then return false end
  return not side or redstone.getInput(side)
end

local function play(buffer)
  while not speaker.playAudio(buffer, CONFIG.volume) do
    os.pullEvent("speaker_audio_empty")
  end
end

local function setSummary(text)
  if waiste and waiste.info.summary ~= text then
    waiste.info.summary = text
    waiste.log(text)
  end
end

local function siren()
  while true do
    if waiste then waiste.info.mode = config.get("waiste.siren.mode") end
    if enabled() then
      setSummary("sounding")
      play(nextChunk())
    else
      setSummary("silent")
      speaker.stop()
      phase, sweepTime = 0, 0
      repeat local event = os.pullEvent() until event == "redstone" or event == "siren_mode"
    end
  end
end

local function remote()
  if not rednet.isOpen() then os.pullEvent("waiste_never") end
  while true do
    local _, msg = rednet.receive(net.CONTROL)
    if type(msg) == "table" and msg.cmd == "siren" and msg.target == os.getComputerID()
      and (msg.mode == "on" or msg.mode == "off" or msg.mode == "auto") then
      config.set("waiste.siren.mode", msg.mode)
      os.queueEvent("siren_mode")
    end
  end
end

parallel.waitForAny(siren, remote)
