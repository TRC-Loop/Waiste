-- beeps once on start, and on every redstone pulse if waiste.beep.side is set
-- waiste.beep.mode: "note" (note block sound) or "sine" (generated tone)
local config = require("config")
local net = require("net")

-- a CC: Infrastructure advanced speaker if there is one (clearer, longer range), else CC's speaker
local speaker = require("infra").speaker() or error("no speaker attached", 0)

local NOTE = { instrument = "bit", volume = 1.0, pitch = 18 }
local SINE = { frequency = 880, duration = 0.2, amplitude = 100, sampleRate = 48000 }

local side = config.get("waiste.beep.side")
local count = 0

local function sineBuffer()
  local buffer = {}
  for i = 1, math.floor(SINE.sampleRate * SINE.duration) do
    buffer[i] = math.floor(math.sin(2 * math.pi * SINE.frequency * i / SINE.sampleRate) * SINE.amplitude)
  end
  return buffer
end

local sine = sineBuffer()

local function beep()
  -- the advanced speaker only plays audio, no note block sounds: it always uses the tone
  if config.get("waiste.beep.mode") == "sine" or not speaker.playNote then
    while not speaker.playAudio(sine) do os.pullEvent("speaker_audio_empty") end
  else
    speaker.playNote(NOTE.instrument, NOTE.volume, NOTE.pitch)
  end
  count = count + 1
  if waiste then waiste.info.summary = ("%d beeps"):format(count) end
end

local function pulses()
  if not side then os.pullEvent("waiste_never") end
  local last = redstone.getInput(side)
  while true do
    os.pullEvent("redstone")
    local now = redstone.getInput(side)
    if now and not last then beep() end
    last = now
  end
end

-- "beep" from TRMNL
local function remote()
  if not rednet.isOpen() then os.pullEvent("waiste_never") end
  while true do
    local _, msg = rednet.receive(net.CONTROL)
    if type(msg) == "table" and msg.cmd == "beep" and msg.target == os.getComputerID() then beep() end
  end
end

beep()
parallel.waitForAny(pulses, remote)
