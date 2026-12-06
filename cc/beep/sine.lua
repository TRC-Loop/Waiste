-- plays a generated sine beep on the attached speaker
local speaker = peripheral.find("speaker") or error("no speaker attached", 0)

local FREQUENCY = 880      -- hz
local DURATION = 0.2       -- seconds
local AMPLITUDE = 100      -- -128 to 127
local SAMPLE_RATE = 48000

local buffer = {}
for i = 1, math.floor(SAMPLE_RATE * DURATION) do
  buffer[i] = math.floor(math.sin(2 * math.pi * FREQUENCY * i / SAMPLE_RATE) * AMPLITUDE)
end

while not speaker.playAudio(buffer) do
  os.pullEvent("speaker_audio_empty")
end
