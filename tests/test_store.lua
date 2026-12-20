VENDOR = dofile('src/vendor/init.lua')
local Store = dofile('src/store.lua')

local files = {}
local ctx = {
  storage = {
    write = function(self, n, d)
      files[n] = d
      return true
    end,
    read = function(self, n)
      if files[n] then
        return files[n]
      end
      return nil, 'not_found'
    end,
  },
}

local fresh = Store.load(ctx)
eq(#fresh.sources, 1, 'one default source')
eq(fresh.sources[1].url, 'https://www.gutenberg.org/ebooks.opds/', 'default catalog')
eq(fresh.active, 1, 'first is active')
eq(fresh.folder, 'Downloads', 'default save folder')

local settings = { active = 2, folder = 'Documents', lang = 'tr', theme = 'dark' }
local sources = {
  { name = 'Gutenberg', url = 'https://www.gutenberg.org/ebooks.opds/', user = 'u', pass = 'p' },
  { name = 'Calibre', url = 'https://calibre.example.com/opds/' },
}
Store.save(ctx, settings, sources)
local loaded = Store.load(ctx)
eq(#loaded.sources, 2, 'two sources round trip')
eq(loaded.sources[2].name, 'Calibre', 'name kept')
eq(loaded.sources[2].url, 'https://calibre.example.com/opds/', 'url kept')
eq(loaded.sources[1].pass, 'p', 'credentials kept')
eq(loaded.active, 2, 'active kept')
eq(loaded.lang, 'tr', 'language kept')
eq(loaded.theme, 'dark', 'theme kept')
eq(loaded.folder, 'Documents', 'folder kept')

sources[1].pass = 'a=b\nc%0A'
Store.save(ctx, settings, sources)
eq(Store.load(ctx).sources[1].pass, 'a=b\nc%0A', 'escaped values round trip')

sources[1].pass = 'hunter2'
Store.save(ctx, settings, sources)
check(files['settings.txt']:find('hunter2', 1, true) == nil, 'the password is not stored in the clear')
eq(Store.load(ctx).sources[1].pass, 'hunter2', 'the password round trips')
files['settings.txt'] = 'v=2\ns.1.url=https://x.example/opds/\ns.1.pass=x1:zz\n'
eq(Store.load(ctx).sources[1].pass, 'x1:zz', 'a corrupt obfuscated value stays as text')

files['settings.txt'] = 'url=https://old.example/opds/\nuser=bob\npass=secret'
local legacy = Store.load(ctx)
eq(legacy.sources[1].url, 'https://old.example/opds/', 'legacy url migrates')
eq(legacy.sources[1].user, 'bob', 'legacy user migrates')
eq(legacy.sources[1].pass, 'secret', 'legacy pass migrates')

Store.save(ctx, { active = 9, folder = '', lang = 'auto', theme = 'auto' }, sources)
local clamped = Store.load(ctx)
eq(clamped.active, 1, 'an out-of-range active index clamps')
eq(clamped.folder, 'Downloads', 'an empty folder falls back')

files['settings.txt'] = '\0\255garbage'
local corrupt = Store.load(ctx)
eq(corrupt.sources[1].url, 'https://www.gutenberg.org/ebooks.opds/', 'corrupt file falls back')

eq(legacy.version, 1, 'a file without v is version 1')
Store.save(ctx, settings, sources)
eq(Store.load(ctx).version, Store.VERSION, 'saved files carry the current version')
eq(Store.load(ctx).future, false, 'the current schema is not from the future')

files['settings.txt'] = 'v=99\ns.1.url=https://new.example/opds/\n'
local future = Store.load(ctx)
eq(future.version, 99, 'a future version is reported')
eq(future.future, true, 'a future version is flagged')
eq(future.sources[1].url, 'https://new.example/opds/', 'future files still load what they can')

files['settings.txt'] = 'v=1\nurl=https://old.example/opds/\nuser=bob\npass=secret\n'
Store.save(ctx, Store.load(ctx), Store.load(ctx).sources)
local upgraded = Store.load(ctx)
eq(upgraded.version, Store.VERSION, 'saving rewrites the current version')
eq(upgraded.sources[1].user, 'bob', 'v1 credentials survive the upgrade')

check(Store.valid_folder('Downloads'), 'a plain folder name is valid')
check(Store.valid_folder('Documents'), 'other writable public folders are valid')
check(not Store.valid_folder('Books'), 'arbitrary folders are rejected')
check(not Store.valid_folder('Pushed Books'), 'read-only public folders are rejected')
check(not Store.valid_folder(''), 'empty folder rejected')
check(not Store.valid_folder('..'), 'parent folder rejected')
check(not Store.valid_folder('a/b'), 'slash rejected')
check(not Store.valid_folder('a\\b'), 'backslash rejected')

files['settings.txt'] = 'v=2\nfolder=Books\ns.1.url=https://x.example/opds/\n'
eq(Store.load(ctx).folder, 'Downloads', 'an unknown folder falls back to Downloads')

files['settings.txt'] = 'v=-1e999\nfolder=../x\ns.1.url=https://x.example/opds/\n'
local weird = Store.load(ctx)
eq(weird.version, 1, 'a huge negative version clamps to 1')
eq(weird.folder, 'Downloads', 'a path-like folder falls back to the default')

local broken_read = {
  storage = {
    read = function()
      error('disk failed')
    end,
    write = function()
      error('disk failed')
    end,
  },
}
local fallback = Store.load(broken_read)
eq(fallback.sources[1].url, 'https://www.gutenberg.org/ebooks.opds/', 'read errors fall back')
eq(Store.save(broken_read, settings, sources), false, 'write errors are reported as failure')
local nope = {
  storage = {
    read = function() end,
    write = function()
      return false
    end,
  },
}
eq(Store.save(nope, settings, sources), false, 'a false host write result is a failure')
