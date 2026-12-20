local C = VENDOR.Caelum

local Source = C.struct('Source')({
  name = C.string(''),
  url = C.string(''),
  user = C.string(''),
  pass = C.string(''),
})

return {
  Source = Source,
  from_table = function(t)
    return Source:new(t or {})
  end,
}
