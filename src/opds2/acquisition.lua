local Util = dofile('src/opds2/util.lua')
local Links = dofile('src/opds2/links.lua')

local Acquisition = {}

local item
item = function(raw, null, depth)
  if type(raw) ~= 'table' or raw == null then
    return nil
  end
  local out = {
    type = Util.string(Util.get(raw, 'type', null), null, 256),
  }
  local child = Util.get(raw, 'child', null)
  if type(child) == 'table' and child ~= null and depth < 4 then
    out.child = {}
    for i = 1, #child do
      local parsed = item(child[i], null, depth + 1)
      if parsed then
        out.child[#out.child + 1] = parsed
      end
    end
  end
  return out
end

local fields = function(link, null)
  local price, currency, indirect = nil, nil, nil
  local props = link.properties
  if type(props) == 'table' and props ~= null then
    local raw_price = Util.get(props, 'price', null)
    if type(raw_price) == 'table' and raw_price ~= null then
      price = Util.number(Util.get(raw_price, 'value', null), null)
      currency = Util.string(Util.get(raw_price, 'currency', null), null, 16)
    else
      price = Util.number(raw_price, null)
    end
    local raw_indirect = Util.get(props, 'indirectAcquisition', null)
    if type(raw_indirect) == 'table' and raw_indirect ~= null then
      indirect = {}
      for i = 1, #raw_indirect do
        local parsed = item(raw_indirect[i], null, 0)
        if parsed then
          indirect[#indirect + 1] = parsed
        end
      end
      if #indirect == 0 then
        indirect = nil
      end
    end
  end
  return price, currency, indirect
end

Acquisition.of = function(link, null)
  local kind = Links.acquisition_kind(link)
  if not kind then
    return nil
  end
  local price, currency, indirect = fields(link, null)
  local media = type(link.type) == 'string' and link.type:lower() or ''
  local html = media:find('html', 1, true) ~= nil
  local paid = kind == 'buy' or (price ~= nil and price > 0)
  local direct = (kind == 'download' or kind == 'acquisition') and not paid and not html and indirect == nil
  return {
    href = link.href,
    type = link.type,
    title = link.title,
    length = link.length,
    rel = link.rel,
    kind = kind,
    price = price,
    currency = currency,
    properties = link.properties,
    indirect = indirect ~= nil,
    indirect_acquisition = indirect,
    paid = paid,
    html = html,
    direct = direct,
  }
end

Acquisition.select = function(links, null)
  local all, direct, preview = {}, {}, {}
  for _, link in ipairs(links) do
    if Links.is_acquisition(link) then
      local acq = Acquisition.of(link, null)
      if acq then
        all[#all + 1] = acq
        if acq.direct then
          direct[#direct + 1] = acq
        elseif acq.kind == 'preview' and not acq.indirect and not acq.html and not acq.paid then
          preview[#preview + 1] = acq
        end
      end
    end
  end
  if #direct > 0 then
    return direct
  end
  if #preview > 0 then
    return preview
  end
  return all
end

return Acquisition
