local I18N = dofile('src/i18n.lua')

local en = I18N.new({ locale = 'en' })
eq(en('app.title'), 'OPDS Browser', 'english title')
eq(en('book.by', { author = 'Lewis Carroll' }), 'by Lewis Carroll', 'interpolation')
eq(en('nav.loading'), 'Loading…', 'nested key')

local tr = I18N.new({ locale = 'tr' })
eq(tr('app.title'), 'OPDS Tarayıcı', 'turkish title')
eq(tr('book.by', { author = 'X' }), 'X tarafından', 'turkish interpolation')
eq(tr('nav.loading'), 'Yükleniyor…', 'turkish loading')

local de = I18N.new({ locale = 'de' })
eq(de('app.title'), 'OPDS-Browser', 'german title')

local xx = I18N.new({ locale = 'xx' })
eq(xx('app.title'), 'OPDS Browser', 'unknown locale falls back to english')

eq(en('no.such.key'), 'no.such.key', 'missing key returns the key')

local auto = I18N.new({ setting = 'auto', locale = 'de' })
eq(auto('app.title'), 'OPDS-Browser', 'auto uses the device locale')
local forced = I18N.new({ setting = 'tr', locale = 'de' })
eq(forced('app.title'), 'OPDS Tarayıcı', 'explicit setting wins')

I18N.new({ locale = 'tr' })
eq(I18N.languages[1][2], 'Otomatik', 'automatic language entry follows the locale')

local Theme = dofile('src/theme.lua')
local fake = function(key)
  return '[' .. key .. ']'
end
eq(Theme.label('auto', fake), '[settings.theme_auto]', 'theme auto goes through i18n')
eq(Theme.label('light', fake), '[settings.theme_light]', 'theme light goes through i18n')
eq(Theme.label('dark', fake), '[settings.theme_dark]', 'theme dark goes through i18n')

local Store = dofile('src/store.lua')
local stored = {
  i18n = { locale = 'fr' },
  storage = {
    read = function()
      return 'v=2\ns.1.url=not a url\n'
    end,
  },
}
eq(Store.load(stored).sources[1].name, 'Catalogue', 'source name fallback is localized')

eq(I18N.locale_of({ i18n = { locale = 'tr_TR' } }), 'tr', 'locale normalized')

for _, entry in ipairs(I18N.languages) do
  if entry[1] ~= 'auto' then
    local t = I18N.new({ locale = entry[1] })
    ne(t('nav.back'), 'nav.back', 'catalog or fallback for ' .. entry[1])
    ne(t('settings.theme'), 'settings.theme', 'theme label for ' .. entry[1])
  end
end
eq(I18N.locale_of({}), 'en', 'no firmware locale means english')

local function flatten(node, prefix, out)
  out = out or {}
  for k, v in pairs(node) do
    local key = prefix and (prefix .. '.' .. k) or k
    if type(v) == 'table' then
      flatten(v, key, out)
    else
      out[key] = true
    end
  end
  return out
end

local en_keys = flatten(dofile('src/i18n_data/en.lua'))
for _, entry in ipairs(I18N.languages) do
  if entry[1] ~= 'auto' then
    local keys = flatten(dofile('src/i18n_data/' .. entry[1]:gsub('%-', '_') .. '.lua'))
    for key in pairs(en_keys) do
      check(keys[key], entry[1] .. ' is missing ' .. key)
    end
  end
end
