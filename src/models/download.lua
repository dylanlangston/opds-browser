local C = VENDOR.Caelum

local Download = C.struct('Download')({
  name = C.string(''),
  status = C.string('running'),
  bytes = C.int(0),
  total = C.int(0),
})

return { Download = Download }
