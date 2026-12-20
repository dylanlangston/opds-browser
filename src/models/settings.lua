local C = VENDOR.Caelum

local Settings = C.struct('Settings')({
  folder = C.string('Downloads'),
  lang = C.string('auto'),
  theme = C.string('auto'),
  active = C.int(1),
  log = C.string('off'),
})

return {
  Settings = Settings,
  from_table = function(t)
    return Settings:new(t or {})
  end,
}
