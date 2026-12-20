local C = VENDOR.Caelum

local Settings = C.struct('Settings')({
  url = C.string(''),
  user = C.string(''),
  pass = C.string(''),
  folder = C.string('Downloads'),
  lang = C.string('auto'),
})

local s = Settings:new({ url = 'https://x.org/opds/', folder = 'Documents' })
eq(s.url, 'https://x.org/opds/', 'typed field round trip')
eq(s.folder, 'Documents', 'override default')
eq(s.lang, 'auto', 'default kept')

s.user = 'dylan'
eq(s.user, 'dylan', 'assign a valid value')

local ok = pcall(function()
  s.url = 42
end)
eq(ok, false, 'a wrong type is refused')

local Book = C.struct('Book')({
  title = C.string(''),
  author = C.string(''),
  cover = C.string('').nullable(),
  href = C.string(''),
})

local b = Book:new({ title = 'Alice', author = 'Carroll', cover = nil, href = 'https://x/1.epub' })
eq(b.title, 'Alice', 'book title')
eq(b.cover, '', 'nullable keeps its default when built')
b.cover = nil
eq(b.cover, nil, 'nullable accepts nil')
local ok_nil = pcall(function()
  b.href = nil
end)
eq(ok_nil, false, 'a plain string refuses nil')

local C2 = VENDOR.Caelum
local Animal = C2.class('Animal')({
  name = C2.string('critter'),
  speak = function(self)
    return self.name .. ' speaks'
  end,
  __init = function(self, init)
    if type(init) == 'table' then
      for k, v in pairs(init) do
        self[k] = v
      end
    end
  end,
})
local Dog = C2.class('Dog', Animal)({
  sound = C2.string('woof'),
  speak = function(self)
    return self.name .. ' says ' .. self.sound
  end,
  __init = function(self, init)
    self:super(init)
  end,
})
local d = Dog:new({ name = 'Rex' })
eq(d:speak(), 'Rex says woof', 'inheritance and methods')
eq(d.name, 'Rex', 'inherited field')
