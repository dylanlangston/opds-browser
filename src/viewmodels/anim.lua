local S = dofile('src/viewmodels/state.lua')
local GUARD = dofile('src/guard.lua')

local Anim = {}

Anim.STEPS = 3
Anim.FRAME_MS = 400

Anim.begin = function(kind, frame_ms, steps)
  if S.anim and S.anim.kind == kind then
    return
  end
  frame_ms = frame_ms or Anim.FRAME_MS
  steps = steps or Anim.STEPS
  S.anim = { kind = kind, frame = 0, steps = steps, frame_ms = frame_ms }
  pcall(function()
    S.ctx:defer_full_refresh(steps * frame_ms)
  end)
  local tick
  tick = function()
    local a = S.anim
    if not a or a.kind ~= kind then
      return
    end
    a.frame = a.frame + 1
    if a.frame >= a.steps then
      S.anim = nil
    end
    if S.ctx then
      pcall(S.ctx.invalidate, S.ctx)
    end
    if S.anim then
      S.ctx:after(frame_ms, function()
        GUARD.safe(tick)
      end)
    end
  end
  S.ctx:after(frame_ms, function()
    GUARD.safe(tick)
  end)
end

Anim.frame = function(kind)
  if S.anim and S.anim.kind == kind then
    return S.anim.frame, S.anim.steps
  end
end

return Anim
