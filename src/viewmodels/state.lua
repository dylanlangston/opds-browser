if package and package.loaded and package.loaded['src/viewmodels/state.lua'] then
  return package.loaded['src/viewmodels/state.lua']
end

local S = {
  screen = 'feed',
  stack = {},
  covers = {},
  queued = {},
  cover_queue = {},
  hits = {},
  query = '',
}

if package and package.loaded then
  package.loaded['src/viewmodels/state.lua'] = S
end

return S
