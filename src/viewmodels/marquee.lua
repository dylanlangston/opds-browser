local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')

local Marquee = {}

local tick

tick = function()
  if not S.ticker then
    return
  end
  S.ticker.steps = S.ticker.steps + 1
  S.ticker.offset = S.ticker.offset + 2
  if S.ticker.steps >= 60 then
    S.ticker = nil
  else
    H.invalidate()
    S.ctx:after(400, tick)
  end
end

Marquee.start = function(e)
  S.ticker = { key = e.id or e.title, offset = 0, steps = 0 }
  H.invalidate()
  S.ctx:after(400, tick)
end

Marquee.stop = function()
  S.ticker = nil
end

return Marquee
