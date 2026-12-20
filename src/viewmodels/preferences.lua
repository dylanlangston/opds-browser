local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local STORE = dofile('src/store.lua')
local THEME = dofile('src/theme.lua')
local I18N = dofile('src/i18n.lua')
local MODELS = dofile('src/models.lua')
local CATALOG = dofile('src/viewmodels/catalog.lua')
local COVERS = dofile('src/viewmodels/covers.lua')
local NAV = dofile('src/viewmodels/nav.lua')
local COVERCACHE = dofile('src/viewmodels/covercache.lua')
local LOG = dofile('src/log.lua')

local Prefs = {}

Prefs.MAX_SOURCES = STORE.MAX_SOURCES

Prefs.save = function()
  local ok = STORE.save(S.ctx, S.settings, S.sources)
  if not ok then
    LOG.warn('prefs', 'save failed')
  end
  return ok
end

Prefs.open_source = function(i)
  S.editing = i
  NAV.go('source')
end

Prefs.edit_source = function(i, field, title)
  local src = S.sources[i]
  if not src then
    return
  end
  S.ctx.input:text({ title = title, text = tostring(src[field] or '') }, function(_, value)
    if value == nil or value == false then
      return
    end
    src[field] = tostring(value)
    if field == 'url' or field == 'user' or field == 'pass' then
      S.web = nil
    end
    Prefs.save()
    if i == S.settings.active and field == 'url' then
      S.reload = true
    end
    H.invalidate()
  end)
end

Prefs.add_source = function()
  if #S.sources >= Prefs.MAX_SOURCES then
    return
  end
  LOG.info('prefs', 'add source')
  S.sources[#S.sources + 1] = MODELS.source({ name = H.T('settings.new_source') })
  Prefs.save()
  Prefs.open_source(#S.sources)
end

Prefs.delete_source = function(i)
  LOG.info('prefs', 'delete source ' .. tostring(i))
  if #S.sources <= 1 then
    return
  end
  local was_active = S.settings.active == i
  S.web = nil
  table.remove(S.sources, i)
  if S.settings.active > i then
    S.settings.active = S.settings.active - 1
  end
  if S.settings.active > #S.sources then
    S.settings.active = #S.sources
  end
  Prefs.save()
  S.screen = 'settings'
  if was_active then
    CATALOG.open(H.source().url)
  else
    H.invalidate()
  end
end

Prefs.cache_count = function()
  return COVERCACHE.count()
end

Prefs.clear_cache = function()
  COVERCACHE.clear()
  COVERS.clear()
  S.cache_count = 0
  H.invalidate()
end

Prefs.cycle_log = function()
  S.settings.log = LOG.next_level()
  LOG.set_level(S.settings.log)
  LOG.info('log', 'level ' .. S.settings.log)
  Prefs.save()
  H.invalidate()
end

Prefs.export_logs = function()
  local name = LOG.export()
  if name then
    H.toast(H.T('diag.exported', { name = name }))
  end
  H.invalidate()
end

Prefs.clear_logs = function()
  LOG.clear()
  H.invalidate()
end

Prefs.edit = function(field, title)
  S.ctx.input:text({ title = title, text = tostring(S.settings[field] or '') }, function(_, value)
    if value == nil or value == false then
      return
    end
    value = tostring(value)
    if field == 'folder' and not STORE.valid_folder(value) then
      return
    end
    S.settings[field] = value
    Prefs.save()
    H.invalidate()
  end)
end

Prefs.cycle_theme = function()
  S.settings.theme = THEME.next(S.settings.theme)
  Prefs.save()
  H.invalidate()
end

Prefs.cycle_language = function()
  local list = I18N.languages
  local at = 1
  for i, entry in ipairs(list) do
    if entry[1] == S.settings.lang then
      at = i
    end
  end
  S.settings.lang = list[at % #list + 1][1]
  Prefs.save()
  local locale = I18N.locale_of(S.ctx)
  S.t = I18N.new({ setting = S.settings.lang, locale = locale })
  S.rtl = I18N.rtl_of(S.settings.lang ~= 'auto' and S.settings.lang or locale)
  H.invalidate()
end

return Prefs
