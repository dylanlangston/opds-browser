local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')

local Pulse = {}

Pulse.start = function()
  if S.pulse_on or not S.ctx then
    return
  end
  S.pulse_on = true
  local tick
  tick = function()
    if not S.busy then
      S.pulse_on, S.pulse = false, 0
      return
    end
    S.pulse = ((S.pulse or 0) + 1) % 3
    H.invalidate()
    S.ctx:after(900, tick)
  end
  S.ctx:after(900, tick)
end

return Pulse
