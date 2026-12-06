-- plays a short beep on the attached speaker
local speaker = peripheral.find("speaker") or error("no speaker attached", 0)

local INSTRUMENT = "bit"   -- bell, pling, chime, harp, bit, ...
local VOLUME = 1.0         -- 0.0 to 3.0
local PITCH = 18           -- 0 to 24

speaker.playNote(INSTRUMENT, VOLUME, PITCH)
