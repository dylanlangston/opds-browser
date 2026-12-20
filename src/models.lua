local Mime = dofile('src/models/mime.lua')
local Settings = dofile('src/models/settings.lua')
local Source = dofile('src/models/source.lua')
local Book = dofile('src/models/book.lua')
local Download = dofile('src/models/download.lua')

local Models = {}

Models.Settings = Settings.Settings
Models.settings = Settings.from_table
Models.Source = Source.Source
Models.source = Source.from_table
Models.Book = Book.Book
Models.prefer = Book.prefer
Models.book = Book.from_entry
Models.Download = Download.Download
Models.extension = Mime.extension
Models.type_label = Mime.label

Models.fields = function(struct)
  local class = struct and (struct.__class_table or struct)
  local out = {}
  for name, meta in pairs(class and class.__fields__ or {}) do
    out[name] = { type = meta.__type, default_value = meta.__default_value }
  end
  return out
end

return Models
