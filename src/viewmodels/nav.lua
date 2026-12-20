local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')

local Nav = {}

Nav.screens = {
  home = true,
  feed = true,
  book = true,
  search = true,
  settings = true,
  source = true,
  diag = true,
}

Nav.go = function(screen)
  if not Nav.screens[screen] then
    return false
  end
  S.screen = screen
  H.invalidate_full()
  return true
end

return Nav
