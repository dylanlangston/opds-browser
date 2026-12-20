-- GIF LZW.
-- Codes are packed LSB-first and grow from min_size+1 up to 12 bits. A clear
-- code resets the dictionary; the "code == next" case is the KwKwK quirk.
-- The code size must be 2..8 (GIF89a) and the table stops at 4096 entries.

local Async = dofile('src/async.lua')

local LZW = {}

local MAX_CODE = 4096

LZW.decode = function(data, min_size)
  if
    type(data) ~= 'string'
    or type(min_size) ~= 'number'
    or min_size < 2
    or min_size > 8
    or min_size % 1 ~= 0
  then
    return ''
  end
  local clear = 2 ^ min_size
  local stop = clear + 1
  local dict, size = {}, clear + 2
  for i = 0, clear - 1 do
    dict[i] = string.char(i)
  end
  local code_size = min_size + 1
  local prev
  local out = {}
  local bitbuf, bitcount, pos = 0, 0, 1
  local next_code = function()
    while bitcount < code_size do
      local b = data:byte(pos)
      if not b then
        return nil
      end
      pos = pos + 1
      bitbuf = bitbuf + b * 2 ^ bitcount
      bitcount = bitcount + 8
    end
    local code = bitbuf % 2 ^ code_size
    bitbuf = math.floor(bitbuf / 2 ^ code_size)
    bitcount = bitcount - code_size
    return code
  end
  local steps = 0
  while true do
    steps = steps + 1
    if steps % 512 == 0 then
      Async.checkpoint()
    end
    local code = next_code()
    if code == nil or code == stop then
      break
    end
    if code == clear then
      dict, size = {}, clear + 2
      for i = 0, clear - 1 do
        dict[i] = string.char(i)
      end
      code_size, prev = min_size + 1, nil
    else
      local entry = dict[code]
      if not entry and prev and code == size then
        entry = prev .. prev:sub(1, 1)
      end
      if not entry then
        break
      end
      out[#out + 1] = entry
      if prev and size < MAX_CODE then
        dict[size] = prev .. entry:sub(1, 1)
        size = size + 1
        if size == 2 ^ code_size and code_size < 12 then
          code_size = code_size + 1
        end
      end
      prev = entry
    end
  end
  return table.concat(out)
end

return LZW
