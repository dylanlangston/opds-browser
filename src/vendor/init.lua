-- Pure-Lua libraries vendored from LuaRocks.
-- The InkApp host has no require()/package system, so everything is packed
-- into this one module and the bundler inlines it into index.lua.
--
--   XmlParser.lua  xml2lua 1.7-0  https://luarocks.org/modules/manoelcampos/xml2lua  (MIT)
--   pl/*.lua       Penlight 1.14.0  https://luarocks.org/modules/tieske/penlight   (MIT)
-- See licenses/ for the full texts.
local V = {}

-- local require(), so the vendored sources stay unmodified
local function require(name)
  local m = V[name]
  if m then return m end
  error('vendored module not found: ' .. tostring(name), 2)
end
V.XmlParser = (function()
--- @module Class providing the actual XML parser.
--  Available options are:
--      * stripWS   
--        Strip non-significant whitespace (leading/trailing) 
--        and do not generate events for empty text elements
--  
--      * expandEntities 
--        Expand entities (standard entities + single char 
--        numeric entities only currently - could be extended 
--        at runtime if suitable DTD parser added elements
--        to table (see obj._ENTITIES). May also be possible
--        to expand multibyre entities for UTF-8 only
--  
--      * errorHandler
--        Custom error handler function 
--
--  NOTE: Boolean options must be set to 'nil' not '0'

---Converts the decimal code of a character to its corresponding char
--if it's a graphical char, otherwise, returns the HTML ISO code
--for that decimal value in the format &#code
--@param code the decimal value to convert to its respective character
local function decimalToHtmlChar(code)
    local num = tonumber(code)
    if num >= 0 and num < 256 then
        return string.char(num)
    end

    return "&#"..code..";"
end

---Converts the hexadecimal code of a character to its corresponding char
--if it's a graphical char, otherwise, returns the HTML ISO code
--for that hexadecimal value in the format &#xCode
--@param code the hexadecimal value to convert to its respective character
local function hexadecimalToHtmlChar(code)
    local num = tonumber(code, 16)
    if num >= 0 and num < 256 then
        return string.char(num)
    end

    return "&#x"..code..";"
end

local XmlParser = {
    -- Private attributes/functions
    _XML        = '^([^<]*)<(%/?)([^>]-)(%/?)>',
    _ATTR1      = '([%w-:_]+)%s*=%s*"(.-)"',
    _ATTR2      = '([%w-:_]+)%s*=%s*\'(.-)\'',
    _CDATA      = '<%!%[CDATA%[(.-)%]%]>',
    _PI         = '<%?(.-)%?>',
    _COMMENT    = '<!%-%-(.-)%-%->',
    _TAG        = '^(.-)%s.*',
    _LEADINGWS  = '^%s+',
    _TRAILINGWS = '%s+$',
    _WS         = '^%s*$',
    _DTD1       = '<!DOCTYPE%s+(.-)%s+(SYSTEM)%s+["\'](.-)["\']%s*(%b[])%s*>',
    _DTD2       = '<!DOCTYPE%s+(.-)%s+(PUBLIC)%s+["\'](.-)["\']%s+["\'](.-)["\']%s*(%b[])%s*>',
    _DTD3       = '<!DOCTYPE%s+(.-)%s+%[%s+.-%]>', -- Inline DTD Schema
    _DTD4       = '<!DOCTYPE%s+(.-)%s+(SYSTEM)%s+["\'](.-)["\']%s*>',
    _DTD5       = '<!DOCTYPE%s+(.-)%s+(PUBLIC)%s+["\'](.-)["\']%s+["\'](.-)["\']%s*>',
    _DTD6       = '<!DOCTYPE%s+(.-)%s+(PUBLIC)%s+["\'](.-)["\']%s*>',

    --Matches an attribute with non-closing double quotes (The equal sign is matched non-greedly by using =+?)
    _ATTRERR1   = '=+?%s*"[^"]*$',
    --Matches an attribute with non-closing single quotes (The equal sign is matched non-greedly by using =+?)
    _ATTRERR2   = '=+?%s*\'[^\']*$',
    --Matches a closing tag such as </person> or the end of a openning tag such as <person>
    _TAGEXT     = '(%/?)>',

    _errstr = { 
        xmlErr = "Error Parsing XML",
        declErr = "Error Parsing XMLDecl",
        declStartErr = "XMLDecl not at start of document",
        declAttrErr = "Invalid XMLDecl attributes",
        piErr = "Error Parsing Processing Instruction",
        commentErr = "Error Parsing Comment",
        cdataErr = "Error Parsing CDATA",
        dtdErr = "Error Parsing DTD",
        endTagErr = "End Tag Attributes Invalid",
        unmatchedTagErr = "Unbalanced Tag",
        incompleteXmlErr = "Incomplete XML Document",
    },

    _ENTITIES = { 
        ["&lt;"] = "<",
        ["&gt;"] = ">",
        ["&amp;"] = "&",
        ["&quot;"] = '"',
        ["&apos;"] = "'",
        ["&#(%d+);"] = decimalToHtmlChar,
        ["&#x(%x+);"] = hexadecimalToHtmlChar,
    },
}

--- Instantiates a XmlParser object.
--@param _handler Handler module to be used to convert the XML string
--               to another formats. See the available handlers at the handler directory.
--               Usually you get an instance to a handler module using, for instance:
--               local handler = require("xmlhandler/tree").
--@param _options Options for this XmlParser instance.
--@see XmlParser.options
function XmlParser.new(_handler, _options)
    local obj = {
        handler = _handler,
        options = _options,
        _stack  = {}
    }

    setmetatable(obj, XmlParser)
    obj.__index = XmlParser
    return obj;
end

---Checks if a function/field exists in a table or in its metatable
--@param table the table to check if it has a given function
--@param elementName the name of the function/field to check if exists
--@return true if the function/field exists, false otherwise
local function fexists(table, elementName)
    if table == nil then
        return false
    end

    if table[elementName] == nil then
        return fexists(getmetatable(table), elementName)
    else
        return true
    end
end

local function err(self, errMsg, pos)
    if self.options.errorHandler then
        self.options.errorHandler(errMsg,pos)
    end
end

--- Removes whitespaces
local function stripWS(self, s)
    if self.options.stripWS then
        s = string.gsub(s,'^%s+','')
        s = string.gsub(s,'%s+$','')
    end
    return s
end

local AMP_ENTITY = "&amp;"

local function parseEntities(self, s)
    if self.options.expandEntities then
        for k,v in pairs(self._ENTITIES) do
            if k ~= AMP_ENTITY then
                s = string.gsub(s,k,v)
            end
        end
        -- Expanded last, so "&amp;lt;" becomes "&lt;" and not "<"
        s = string.gsub(s, AMP_ENTITY, self._ENTITIES[AMP_ENTITY])
    end

    return s
end

--- Parses a string representing a tag.
--@param s String containing tag text
--@return a {name, attrs} table
-- where name is the name of the tag and attrs 
-- is a table containing the attributes of the tag
local function parseTag(self, s)
    local tag_name = string.gsub(s, self._TAG, '%1')
    if self.options.subHyphens then
        tag_name = string.gsub(tag_name, '-', '_')
    end
    local tag = {
            name = tag_name,
            attrs = {}
          }            

    local parseFunction = function (k, v) 
            tag.attrs[k] = parseEntities(self, v)
            tag.attrs._ = 1 
          end
                          
    string.gsub(s, self._ATTR1, parseFunction) 
    string.gsub(s, self._ATTR2, parseFunction)

    if tag.attrs._ then
        tag.attrs._ = nil
    else 
        tag.attrs = nil
    end

    return tag
end

local function parseXmlDeclaration(self, xml, f)
    -- XML Declaration
    f.match, f.endMatch, f.text = string.find(xml, self._PI, f.pos)
    if not f.match then 
        err(self, self._errstr.declErr, f.pos)
    end 

    if f.match ~= 1 then
        -- Must be at start of doc if present
        err(self, self._errstr.declStartErr, f.pos)
    end

    local tag = parseTag(self, f.text) 
    -- TODO: Check if attributes are valid
    -- Check for version (mandatory)
    if tag.attrs and tag.attrs.version == nil then
        err(self, self._errstr.declAttrErr, f.pos)
    end

    if fexists(self.handler, 'decl') then 
        self.handler:decl(tag, f.match, f.endMatch)
    end    

    return tag
end

local function parseXmlProcessingInstruction(self, xml, f)
    local tag = {}

    -- XML Processing Instruction (PI)
    f.match, f.endMatch, f.text = string.find(xml, self._PI, f.pos)
    if not f.match then 
        err(self, self._errstr.piErr, f.pos)
    end 
    if fexists(self.handler, 'pi') then 
        -- Parse PI attributes & text
        tag = parseTag(self, f.text) 
        local pi = string.sub(f.text, string.len(tag.name)+1)
        if pi ~= "" then
            if tag.attrs then
                tag.attrs._text = pi
            else
                tag.attrs = { _text = pi }
            end
        end
        self.handler:pi(tag, f.match, f.endMatch) 
    end

    return tag
end

local function parseComment(self, xml, f)
    f.match, f.endMatch, f.text = string.find(xml, self._COMMENT, f.pos)
    if not f.match then 
        err(self, self._errstr.commentErr, f.pos)
    end 

    if fexists(self.handler, 'comment') then 
        f.text = parseEntities(self, stripWS(self, f.text))
        self.handler:comment(f.text, next, f.match, f.endMatch)
    end
end

local function _parseDtd(self, xml, pos)
    -- match,endMatch,root,type,name,uri,internal
    local dtdPatterns = {self._DTD1, self._DTD2, self._DTD3, self._DTD4, self._DTD5, self._DTD6}

    for _, dtd in pairs(dtdPatterns) do
        local m,e,r,t,n,u,i = string.find(xml, dtd, pos)
        if m then
            return m, e, {_root=r, _type=t, _name=n, _uri=u, _internal=i} 
        end
    end

    return nil
end

local function parseDtd(self, xml, f)
    f.match, f.endMatch, _ = _parseDtd(self, xml, f.pos)
    if not f.match then 
        err(self, self._errstr.dtdErr, f.pos)
    end 

    if fexists(self.handler, 'dtd') then
        local tag = {name="DOCTYPE", value=string.sub(xml, f.match+10, f.endMatch-1)}
        self.handler:dtd(tag, f.match, f.endMatch)
    end
end

local function parseCdata(self, xml, f)
    f.match, f.endMatch, f.text = string.find(xml, self._CDATA, f.pos)
    if not f.match then 
        err(self, self._errstr.cdataErr, f.pos)
    end 

    if fexists(self.handler, 'cdata') then
        self.handler:cdata(f.text, nil, f.match, f.endMatch)
    end    
end

--- Parse a Normal tag
-- Need check for embedded '>' in attribute value and extend
-- match recursively if necessary eg. <tag attr="123>456"> 
local function parseNormalTag(self, xml, f)
    --Check for errors
    while 1 do
        --If there isn't an attribute without closing quotes (single or double quotes)
        --then breaks to follow the normal processing of the tag.
        --Otherwise, try to find where the quotes close.
        f.errStart, f.errEnd = string.find(f.tagstr, self._ATTRERR1)        

        if f.errEnd == nil then
            f.errStart, f.errEnd = string.find(f.tagstr, self._ATTRERR2)
            if f.errEnd == nil then
                break
            end
        end
        
        f.extStart, f.extEnd, f.endt2 = string.find(xml, self._TAGEXT, f.endMatch+1)
        f.tagstr = f.tagstr .. string.sub(xml, f.endMatch, f.extEnd-1)
        if not f.match then 
            err(self, self._errstr.xmlErr, f.pos)
        end 
        f.endMatch = f.extEnd
    end 

    -- Extract tag name and attrs
    local tag = parseTag(self, f.tagstr) 

    if (f.endt1=="/") then
        if fexists(self.handler, 'endtag') then
            if tag.attrs then
                -- Shouldn't have any attributes in endtag
                err(self, string.format("%s (/%s)", self._errstr.endTagErr, tag.name), f.pos)
            end
            if table.remove(self._stack) ~= tag.name then
                err(self, string.format("%s (/%s)", self._errstr.unmatchedTagErr, tag.name), f.pos)
            end
            self.handler:endtag(tag, f.match, f.endMatch)
        end
    else
        table.insert(self._stack, tag.name)

        if fexists(self.handler, 'starttag') then
            self.handler:starttag(tag, f.match, f.endMatch)
        end

        -- Self-Closing Tag
        if (f.endt2=="/") then
            table.remove(self._stack)
            if fexists(self.handler, 'endtag') then
                self.handler:endtag(tag, f.match, f.endMatch)
            end
        end
    end

    return tag
end

local function parseTagType(self, xml, f)
    -- Test for tag type
    if string.find(string.sub(f.tagstr, 1, 5), "?xml%s") then
        parseXmlDeclaration(self, xml, f)
    elseif string.sub(f.tagstr, 1, 1) == "?" then
        parseXmlProcessingInstruction(self, xml, f)
    elseif string.sub(f.tagstr, 1, 3) == "!--" then
        parseComment(self, xml, f)
    elseif string.sub(f.tagstr, 1, 8) == "!DOCTYPE" then
        parseDtd(self, xml, f)
    elseif string.sub(f.tagstr, 1, 8) == "![CDATA[" then
        parseCdata(self, xml, f)
    else
        parseNormalTag(self, xml, f)
    end
end

--- Get next tag (first pass - fix exceptions below).
--@return true if the next tag could be got, false otherwise
local function getNextTag(self, xml, f)
  f.match, f.endMatch, f.text, f.endt1, f.tagstr, f.endt2 = string.find(xml, self._XML, f.pos)
  if not f.match then 
      if string.find(xml, self._WS, f.pos) then
          -- No more text - check document complete
          if #self._stack ~= 0 then
              err(self, self._errstr.incompleteXmlErr, f.pos)
          else
              return false 
          end
      else
          -- Unparsable text
          err(self, self._errstr.xmlErr, f.pos)
      end
  end 

  f.text = f.text or ''
  f.tagstr = f.tagstr or ''
  f.match = f.match or 0
  
  return f.endMatch ~= nil
end

--Main function which starts the XML parsing process
--@param xml the XML string to parse
--@param parseAttributes indicates if tag attributes should be parsed or not. 
--       If omitted, the default value is true.
function XmlParser:parse(xml, parseAttributes)
    if type(self) ~= "table" or getmetatable(self) ~= XmlParser then
        error("You must call xmlparser:parse(parameters) instead of xmlparser.parse(parameters)")
    end

    if parseAttributes == nil then
       parseAttributes = true
    end

    self.handler.parseAttributes = parseAttributes

    --Stores string.find results and parameters
    --and other auxiliar variables
    local f = {
        --string.find return
        match = 0,
        endMatch = 0,
        -- text, end1, tagstr, end2,

        --string.find parameters and auxiliar variables
        pos = 1,
        -- startText, endText,
        -- errStart, errEnd, extStart, extEnd,
    }

    while f.match do
        if not getNextTag(self, xml, f) then
            break
        end
        
        -- Handle leading text
        f.startText = f.match
        f.endText = f.match + string.len(f.text) - 1
        f.match = f.match + string.len(f.text)
        f.text = parseEntities(self, stripWS(self, f.text))
        if f.text ~= "" and fexists(self.handler, 'text') then
            self.handler:text(f.text, nil, f.match, f.endText)
        end

        parseTagType(self, xml, f)
        f.pos = f.endMatch + 1
    end
end

XmlParser.__index = XmlParser
return XmlParser

end)()
V['pl.compat'] = (function(require)
----------------
--- Lua 5.1/5.2/5.3 compatibility.
-- Injects `table.pack`, `table.unpack`, and `package.searchpath` in the global
-- environment, to make sure they are available for Lua 5.1 and LuaJIT.
--
-- All other functions are exported as usual in the returned module table.
--
-- NOTE: everything in this module is also available in `pl.utils`.
-- @module pl.compat
local compat = {}

--- boolean flag this is Lua 5.1 (or LuaJIT).
-- @field lua51
compat.lua51 = _VERSION == 'Lua 5.1'

--- boolean flag this is LuaJIT.
-- @field jit
compat.jit = (tostring(assert):match('builtin') ~= nil)

--- boolean flag this is LuaJIT with 5.2 compatibility compiled in.
-- @field jit52
if compat.jit then
    -- 'goto' is a keyword when 52 compatibility is enabled in LuaJit
    compat.jit52 = not loadstring("local goto = 1")
end

--- the directory separator character for the current platform.
-- @field dir_separator
compat.dir_separator = _G.package and _G.package.config:sub(1, 1) or '/'

--- boolean flag this is a Windows platform.
-- @field is_windows
compat.is_windows = compat.dir_separator == '\\'

--- execute a shell command, in a compatible and platform independent way.
-- This is a compatibility function that returns the same for Lua 5.1 and
-- Lua 5.2+.
--
-- NOTE: Windows systems can use signed 32bit integer exitcodes. Posix systems
-- only use exitcodes 0-255, anything else is undefined.
--
-- NOTE2: In Lua 5.2 and 5.3 a Windows exitcode of -1 would not properly be
-- returned, this function will return it properly for all versions.
-- @param cmd a shell command
-- @return true if successful
-- @return actual return code
function compat.execute(cmd)
    local res1,res2,res3 = os.execute(cmd)
    if res2 == "No error" and res3 == 0 and compat.is_windows then
      -- os.execute bug in Lua 5.2/5.3 not reporting -1 properly on Windows
      -- this was fixed in 5.4
      res3 = -1
    end
    if compat.lua51 and not compat.jit52 then
        if compat.is_windows then
            return res1==0,res1
        else
            res1 = res1 > 255 and res1 / 256 or res1
            return res1==0,res1
        end
    else
        if compat.is_windows then
            return res3==0,res3
        else
            return not not res1,res3
        end
    end
end

----------------
-- Load Lua code as a text or binary chunk (in a Lua 5.2 compatible way).
-- @param ld code string or loader
-- @param[opt] source name of chunk for errors
-- @param[opt] mode 'b', 't' or 'bt'
-- @param[opt] env environment to load the chunk in
-- @function compat.load

---------------
-- Get environment of a function (in a Lua 5.1 compatible way).
-- Not 100% compatible, so with Lua 5.2 it may return nil for a function with no
-- global references!
-- Based on code by [Sergey Rozhenko](http://lua-users.org/lists/lua-l/2010-06/msg00313.html)
-- @param f a function or a call stack reference
-- @function compat.getfenv

---------------
-- Set environment of a function (in a Lua 5.1 compatible way).
-- @param f a function or a call stack reference
-- @param env a table that becomes the new environment of `f`
-- @function compat.setfenv

if compat.lua51 then -- define Lua 5.2 style load()
    if not compat.jit then -- but LuaJIT's load _is_ compatible
        local lua51_load = load
        function compat.load(str,src,mode,env)
            local chunk,err
            if type(str) == 'string' then
                if str:byte(1) == 27 and not (mode or 'bt'):find 'b' then
                    return nil,"attempt to load a binary chunk"
                end
                chunk,err = loadstring(str,src)
            else
                chunk,err = lua51_load(str,src)
            end
            if chunk and env then setfenv(chunk,env) end
            return chunk,err
        end
    else
        compat.load = load
    end
    compat.setfenv, compat.getfenv = setfenv, getfenv
else
    compat.load = load
    -- setfenv/getfenv replacements for Lua 5.2
    -- by Sergey Rozhenko
    -- http://lua-users.org/lists/lua-l/2010-06/msg00313.html
    -- Roberto Ierusalimschy notes that it is possible for getfenv to return nil
    -- in the case of a function with no globals:
    -- http://lua-users.org/lists/lua-l/2010-06/msg00315.html
    function compat.setfenv(f, t)
        f = (type(f) == 'function' and f or debug.getinfo(f + 1, 'f').func)
        local name
        local up = 0
        repeat
            up = up + 1
            name = debug.getupvalue(f, up)
        until name == '_ENV' or name == nil
        if name then
            debug.upvaluejoin(f, up, function() return name end, 1) -- use unique upvalue
            debug.setupvalue(f, up, t)
        end
        if f ~= 0 then return f end
    end

    function compat.getfenv(f)
        local f = f or 0
        f = (type(f) == 'function' and f or debug.getinfo(f + 1, 'f').func)
        local name, val
        local up = 0
        repeat
            up = up + 1
            name, val = debug.getupvalue(f, up)
        until name == '_ENV' or name == nil
        return val
    end
end


--- Global exported functions (for Lua 5.1 & LuaJIT)
-- @section lua52

--- pack an argument list into a table.
-- @param ... any arguments
-- @return a table with field n set to the length
-- @function table.pack
if not table.pack then
    function table.pack (...)       -- luacheck: ignore
        return {n=select('#',...); ...}
    end
end

--- unpack a table and return the elements.
--
-- NOTE: this version does NOT honor the n field, and hence it is not nil-safe.
-- See `utils.unpack` for a version that is nil-safe.
-- @param t table to unpack
-- @param[opt] i index from which to start unpacking, defaults to 1
-- @param[opt] j index of the last element to unpack, defaults to #t
-- @return multiple return values from the table
-- @function table.unpack
-- @see utils.unpack
if not table.unpack then
    table.unpack = unpack           -- luacheck: ignore
end

--- return the full path where a file name would be matched.
-- This function was introduced in Lua 5.2, so this compatibility version
-- will be injected in Lua 5.1 engines.
-- @string name file name, possibly dotted
-- @string path a path-template in the same form as package.path or package.cpath
-- @string[opt] sep template separate character to be replaced by path separator. Default: "."
-- @string[opt] rep the path separator to use, defaults to system separator. Default; "/" on Unixes, "\" on Windows.
-- @see path.package_path
-- @function package.searchpath
-- @return on success: path of the file
-- @return on failure: nil, error string listing paths tried
if package and not package.searchpath then
    function package.searchpath (name,path,sep,rep)    -- luacheck: ignore
        if type(name) ~= "string" then
            error(("bad argument #1 to 'searchpath' (string expected, got %s)"):format(type(path)), 2)
        end
        if type(path) ~= "string" then
            error(("bad argument #2 to 'searchpath' (string expected, got %s)"):format(type(path)), 2)
        end
        if sep ~= nil and type(sep) ~= "string" then
            error(("bad argument #3 to 'searchpath' (string expected, got %s)"):format(type(path)), 2)
        end
        if rep ~= nil and type(rep) ~= "string" then
            error(("bad argument #4 to 'searchpath' (string expected, got %s)"):format(type(path)), 2)
        end
        sep = sep or "."
        rep = rep or compat.dir_separator
        do
          local s, e = name:find(sep, nil, true)
          while s do
            name = name:sub(1, s-1) .. rep .. name:sub(e+1, -1)
            s, e = name:find(sep, s + #rep + 1, true)
          end
        end
        local tried = {}
        for m in path:gmatch('[^;]+') do
            local nm = m:gsub('?', name)
            tried[#tried+1] = nm
            local f = io.open(nm,'r')
            if f then f:close(); return nm end
        end
        return nil, "\tno file '" .. table.concat(tried, "'\n\tno file '") .. "'"
    end
end

--- Global exported functions (for Lua < 5.4)
-- @section lua54

--- raise a warning message.
-- This functions mimics the `warn` function added in Lua 5.4.
-- @function warn
-- @param ... any arguments
if not rawget(_G, "warn") then
    local enabled = false
    local function warn(arg1, ...)
        if type(arg1) == "string" and arg1:sub(1, 1) == "@" then
            -- control message
            if arg1 == "@on" then
                enabled = true
                return
            end
            if arg1 == "@off" then
                enabled = false
                return
            end
            return -- ignore unknown control messages
        end
        if enabled then
          io.stderr:write("Lua warning: ", arg1, ...)
          io.stderr:write("\n")
        end
    end
    -- use rawset to bypass OpenResty's protection of global scope
    rawset(_G, "warn", warn)
end

return compat

end)(require)
V['pl.utils'] = (function(require)
--- Generally useful routines.
-- See  @{01-introduction.md.Generally_useful_functions|the Guide}.
--
-- Dependencies: `pl.compat`, all exported fields and functions from
-- `pl.compat` are also available in this module.
--
-- @module pl.utils
local format = string.format
local compat = require 'pl.compat'
local stdout = io and io.stdout
local append = table.insert
local concat = table.concat
local _unpack = table.unpack  -- always injected by 'compat'
local find = string.find
local sub = string.sub
local next = next
local floor = math.floor

local is_windows = compat.is_windows
local err_mode = 'default'
local raise
local operators
local _function_factories = {}


local utils = { _VERSION = "1.14.0" }
for k, v in pairs(compat) do utils[k] = v  end

--- Some standard patterns
-- @table patterns
utils.patterns = {
    FLOAT = '[%+%-%d]%d*%.?%d*[eE]?[%+%-]?%d*', -- floating point number
    INTEGER = '[+%-%d]%d*',                     -- integer number
    IDEN = '[%a_][%w_]*',                       -- identifier
    FILE = '[%a%.\\][:%][%w%._%-\\]*',          -- file
}


--- Standard meta-tables as used by other Penlight modules
-- @table stdmt
-- @field List the List metatable
-- @field Map the Map metatable
-- @field Set the Set metatable
-- @field MultiMap the MultiMap metatable
utils.stdmt = {
    List = {_name='List'},
    Map = {_name='Map'},
    Set = {_name='Set'},
    MultiMap = {_name='MultiMap'},
}


--- pack an argument list into a table.
-- @param ... any arguments
-- @return a table with field `n` set to the length
-- @function utils.pack
-- @see compat.pack
-- @see utils.npairs
-- @see utils.unpack
utils.pack = table.pack  -- added here to be symmetrical with unpack

--- unpack a table and return its contents.
--
-- NOTE: this implementation differs from the Lua implementation in the way
-- that this one DOES honor the `n` field in the table `t`, such that it is 'nil-safe'.
-- @param t table to unpack
-- @param[opt] i index from which to start unpacking, defaults to 1
-- @param[opt] j index of the last element to unpack, defaults to `t.n` or else `#t`
-- @return multiple return values from the table
-- @function utils.unpack
-- @see compat.unpack
-- @see utils.pack
-- @see utils.npairs
-- @usage
-- local t = table.pack(nil, nil, nil, 4)
-- local a, b, c, d = table.unpack(t)   -- this `unpack` is NOT nil-safe, so d == nil
--
-- local a, b, c, d = utils.unpack(t)   -- this is nil-safe, so d == 4
function utils.unpack(t, i, j)
    return _unpack(t, i or 1, j or t.n or #t)
end

--- print an arbitrary number of arguments using a format.
-- Output will be sent to `stdout`.
-- @param fmt The format (see `string.format`)
-- @param ... Extra arguments for format
function utils.printf(fmt, ...)
    utils.assert_string(1, fmt)
    utils.fprintf(stdout, fmt, ...)
end

--- write an arbitrary number of arguments to a file using a format.
-- @param f File handle to write to.
-- @param fmt The format (see `string.format`).
-- @param ... Extra arguments for format
function utils.fprintf(f,fmt,...)
    utils.assert_string(2,fmt)
    f:write(format(fmt,...))
end

do
    local function import_symbol(T,k,v,libname)
        local key = rawget(T,k)
        -- warn about collisions!
        if key and k ~= '_M' and k ~= '_NAME' and k ~= '_PACKAGE' and k ~= '_VERSION' then
            utils.fprintf(io.stderr,"warning: '%s.%s' will not override existing symbol\n",libname,k)
            return
        end
        rawset(T,k,v)
    end

    local function lookup_lib(T,t)
        for k,v in pairs(T) do
            if v == t then return k end
        end
        return '?'
    end

    local already_imported = {}

    --- take a table and 'inject' it into the local namespace.
    -- @param t The table (table), or module name (string), defaults to this `utils` module table
    -- @param T An optional destination table (defaults to callers environment)
    function utils.import(t,T)
        T = T or _G
        t = t or utils
        if type(t) == 'string' then
            t = require (t)
        end
        local libname = lookup_lib(T,t)
        if already_imported[t] then return end
        already_imported[t] = libname
        for k,v in pairs(t) do
            import_symbol(T,k,v,libname)
        end
    end
end

--- return either of two values, depending on a condition.
-- @param cond A condition
-- @param value1 Value returned if cond is truthy
-- @param value2 Value returned if cond is falsy
function utils.choose(cond, value1, value2)
    if cond then
        return value1
    else
        return value2
    end
end

--- convert an array of values to strings.
-- @param t a list-like table
-- @param[opt] temp (table) buffer to use, otherwise allocate
-- @param[opt] tostr custom tostring function, called with (value,index). Defaults to `tostring`.
-- @return the converted buffer
function utils.array_tostring (t,temp,tostr)
    temp, tostr = temp or {}, tostr or tostring
    for i = 1,#t do
        temp[i] = tostr(t[i],i)
    end
    return temp
end



--- is the object of the specified type?
-- If the type is a string, then use type, otherwise compare with metatable
-- @param obj An object to check
-- @param tp String of what type it should be
-- @return boolean
-- @usage utils.is_type("hello world", "string")   --> true
-- -- or check metatable
-- local my_mt = {}
-- local my_obj = setmetatable(my_obj, my_mt)
-- utils.is_type(my_obj, my_mt)  --> true
function utils.is_type (obj,tp)
    if type(tp) == 'string' then return type(obj) == tp end
    local mt = getmetatable(obj)
    return tp == mt
end



--- an iterator with indices, similar to `ipairs`, but with a range.
-- This is a nil-safe index based iterator that will return `nil` when there
-- is a hole in a list. To be safe ensure that table `t.n` contains the length.
-- @tparam table t the table to iterate over
-- @tparam[opt=1] integer i_start start index
-- @tparam[opt=t.n or #t] integer i_end end index
-- @tparam[opt=1] integer step step size
-- @treturn integer index
-- @treturn any value at index (which can be `nil`!)
-- @see utils.pack
-- @see utils.unpack
-- @usage
-- local t = utils.pack(nil, 123, nil)  -- adds an `n` field when packing
--
-- for i, v in utils.npairs(t, 2) do  -- start at index 2
--   t[i] = tostring(t[i])
-- end
--
-- -- t = { n = 3, [2] = "123", [3] = "nil" }
function utils.npairs(t, i_start, i_end, step)
  step = step or 1
  if step == 0 then
    error("iterator step-size cannot be 0", 2)
  end
  local i = (i_start or 1) - step
  i_end = i_end or t.n or #t
  if step < 0 then
    return function()
      i = i + step
      if i < i_end then
        return nil
      end
      return i, t[i]
    end

  else
    return function()
      i = i + step
      if i > i_end then
        return nil
      end
      return i, t[i]
    end
  end
end



--- an iterator over all non-integer keys (inverse of `ipairs`).
-- It will skip any key that is an integer number, so negative indices or an
-- array with holes will not return those either (so it returns slightly less than
-- 'the inverse of `ipairs`').
--
-- This uses `pairs` under the hood, so any value that is iterable using `pairs`
-- will work with this function.
-- @tparam table t the table to iterate over
-- @treturn key
-- @treturn value
-- @usage
-- local t = {
--   "hello",
--   "world",
--   hello = "hallo",
--   world = "Welt",
-- }
--
-- for k, v in utils.kpairs(t) do
--   print("German: ", v)
-- end
--
-- -- output;
-- -- German: hallo
-- -- German: Welt
function utils.kpairs(t)
  local index
  return function()
    local value
    while true do
      index, value = next(t, index)
      if type(index) ~= "number" or floor(index) ~= index then
        break
      end
    end
    return index, value
  end
end



--- Error handling
-- @section Error-handling

--- assert that the given argument is in fact of the correct type.
-- @param n argument index
-- @param val the value
-- @param tp the type
-- @param verify an optional verification function
-- @param msg an optional custom message
-- @param lev optional stack position for trace, default 2
-- @return the validated value
-- @raise if `val` is not the correct type
-- @usage
-- local param1 = assert_arg(1,"hello",'table')  --> error: argument 1 expected a 'table', got a 'string'
-- local param4 = assert_arg(4,'!@#$%^&*','string',path.isdir,'not a directory')
--      --> error: argument 4: '!@#$%^&*' not a directory
function utils.assert_arg (n,val,tp,verify,msg,lev)
    if type(val) ~= tp then
        error(("argument %d expected a '%s', got a '%s'"):format(n,tp,type(val)),lev or 2)
    end
    if verify and not verify(val) then
        error(("argument %d: '%s' %s"):format(n,val,msg),lev or 2)
    end
    return val
end

--- creates an Enum or constants lookup table for improved error handling.
-- This helps prevent magic strings in code by throwing errors for accessing
-- non-existing values, and/or converting strings/identifiers to other values.
--
-- Calling on the object does the same, but returns a soft error; `nil + err`, if
-- the call is successful (the key exists), it will return the value.
--
-- When calling with varargs or an array the values will be equal to the keys.
-- The enum object is read-only.
-- @tparam table|vararg ... the input for the Enum. If varargs or an array then the
-- values in the Enum will be equal to the names (must be strings), if a hash-table
-- then values remain (any type), and the keys must be strings.
-- @return Enum object (read-only table/object)
-- @usage -- Enum access at runtime
-- local obj = {}
-- obj.MOVEMENT = utils.enum("FORWARD", "REVERSE", "LEFT", "RIGHT")
--
-- if current_movement == obj.MOVEMENT.FORWARD then
--   -- do something
--
-- elseif current_movement == obj.MOVEMENT.REVERES then
--   -- throws error due to typo 'REVERES', so a silent mistake becomes a hard error
--   -- "'REVERES' is not a valid value (expected one of: 'FORWARD', 'REVERSE', 'LEFT', 'RIGHT')"
--
-- end
-- @usage -- standardized error codes
-- local obj = {
--   ERR = utils.enum {
--     NOT_FOUND = "the item was not found",
--     OUT_OF_BOUNDS = "the index is outside the allowed range"
--   },
--
--   some_method = function(self)
--     return nil, self.ERR.OUT_OF_BOUNDS
--   end,
-- }
--
-- local result, err = obj:some_method()
-- if not result then
--   if err == obj.ERR.NOT_FOUND then
--     -- check on error code, not magic strings
--
--   else
--     -- return the error description, contained in the constant
--     return nil, "error: "..err  -- "error: the index is outside the allowed range"
--   end
-- end
-- @usage -- validating/converting user-input
-- local color = "purple"
-- local ansi_colors = utils.enum {
--   black     = 30,
--   red       = 31,
--   green     = 32,
-- }
-- local color_code, err = ansi_colors(color) -- calling on the object, returns the value from the enum
-- if not color_code then
--   print("bad 'color', " .. err)
--   -- "bad 'color', 'purple' is not a valid value (expected one of: 'black', 'red', 'green')"
--   os.exit(1)
-- end
function utils.enum(...)
  local first = select(1, ...)
  local enum = {}
  local lst

  if type(first) ~= "table" then
    -- vararg with strings
    lst = utils.pack(...)
    for i, value in utils.npairs(lst) do
      utils.assert_arg(i, value, "string")
      enum[value] = value
    end

  else
    -- table/array with values
    utils.assert_arg(1, first, "table")
    lst = {}
    -- first add array part
    for i, value in ipairs(first) do
      if type(value) ~= "string" then
        error(("expected 'string' but got '%s' at index %d"):format(type(value), i), 2)
      end
      lst[i] = value
      enum[value] = value
    end
    -- add key-ed part
    for key, value in utils.kpairs(first) do
      if type(key) ~= "string" then
        error(("expected key to be 'string' but got '%s'"):format(type(key)), 2)
      end
      if enum[key] then
        error(("duplicate entry in array and hash part: '%s'"):format(key), 2)
      end
      enum[key] = value
      lst[#lst+1] = key
    end
  end

  if not lst[1] then
    error("expected at least 1 entry", 2)
  end

  local valid = "(expected one of: '" .. concat(lst, "', '") .. "')"
  setmetatable(enum, {
    __index = function(self, key)
      error(("'%s' is not a valid value %s"):format(tostring(key), valid), 2)
    end,
    __newindex = function(self, key, value)
      error("the Enum object is read-only", 2)
    end,
    __call = function(self, key)
      if type(key) == "string" then
        local v = rawget(self, key)
        if v ~= nil then
          return v
        end
      end
      return nil, ("'%s' is not a valid value %s"):format(tostring(key), valid)
    end
  })

  return enum
end


--- process a function argument.
-- This is used throughout Penlight and defines what is meant by a function:
-- Something that is callable, or an operator string as defined by <code>pl.operator</code>,
-- such as '>' or '#'. If a function factory has been registered for the type, it will
-- be called to get the function.
-- @param idx argument index
-- @param f a function, operator string, or callable object
-- @param msg optional error message
-- @return a callable
-- @raise if idx is not a number or if f is not callable
function utils.function_arg (idx,f,msg)
    utils.assert_arg(1,idx,'number')
    local tp = type(f)
    if tp == 'function' then return f end  -- no worries!
    -- ok, a string can correspond to an operator (like '==')
    if tp == 'string' then
        if not operators then operators = require 'pl.operator'.optable end
        local fn = operators[f]
        if fn then return fn end
        local fn, err = utils.string_lambda(f)
        if not fn then error(err..': '..f) end
        return fn
    elseif tp == 'table' or tp == 'userdata' then
        local mt = getmetatable(f)
        if not mt then error('not a callable object',2) end
        local ff = _function_factories[mt]
        if not ff then
            if not mt.__call then error('not a callable object',2) end
            return f
        else
            return ff(f) -- we have a function factory for this type!
        end
    end
    if not msg then msg = " must be callable" end
    if idx > 0 then
        error("argument "..idx..": "..msg,2)
    else
        error(msg,2)
    end
end


--- assert the common case that the argument is a string.
-- @param n argument index
-- @param val a value that must be a string
-- @return the validated value
-- @raise val must be a string
-- @usage
-- local val = 42
-- local param2 = utils.assert_string(2, val) --> error: argument 2 expected a 'string', got a 'number'
function utils.assert_string (n, val)
    return utils.assert_arg(n,val,'string',nil,nil,3)
end

--- control the error strategy used by Penlight.
-- This is a global setting that controls how `utils.raise` behaves:
--
-- - 'default': return `nil + error` (this is the default)
-- - 'error': throw a Lua error
-- - 'quit': exit the program
--
-- @param mode either 'default', 'quit'  or 'error'
-- @see utils.raise
function utils.on_error (mode)
    mode = tostring(mode)
    if ({['default'] = 1, ['quit'] = 2, ['error'] = 3})[mode] then
      err_mode = mode
    else
      -- fail loudly
      local err = "Bad argument expected string; 'default', 'quit', or 'error'. Got '"..tostring(mode).."'"
      if err_mode == 'default' then
        error(err, 2)  -- even in 'default' mode fail loud in this case
      end
      raise(err)
    end
end

--- used by Penlight functions to return errors. Its global behaviour is controlled
-- by `utils.on_error`.
-- To use this function you MUST use it in conjunction with `return`, since it might
-- return `nil + error`.
-- @param err the error string.
-- @see utils.on_error
-- @usage
-- if some_condition then
--   return utils.raise("some condition was not met")  -- MUST use 'return'!
-- end
function utils.raise (err)
    if err_mode == 'default' then
        return nil, err
    elseif err_mode == 'quit' then
        return utils.quit(err)
    else
        error(err, 2)
    end
end
raise = utils.raise



--- File handling
-- @section files

--- return the contents of a file as a string
-- @param filename The file path
-- @param is_bin open in binary mode
-- @return file contents
function utils.readfile(filename,is_bin)
    local mode = is_bin and 'b' or ''
    utils.assert_string(1,filename)
    local f,open_err = io.open(filename,'r'..mode)
    if not f then return raise (open_err) end
    local res,read_err = f:read('*a')
    f:close()
    if not res then
        -- Errors in io.open have "filename: " prefix,
        -- error in file:read don't, add it.
        return raise (filename..": "..read_err)
    end
    return res
end

--- write a string to a file
-- @param filename The file path
-- @param str The string
-- @param is_bin open in binary mode
-- @return true or nil
-- @return error message
-- @raise error if filename or str aren't strings
function utils.writefile(filename,str,is_bin)
    local mode = is_bin and 'b' or ''
    utils.assert_string(1,filename)
    utils.assert_string(2,str)
    local f,err = io.open(filename,'w'..mode)
    if not f then return raise(err) end
    local ok, write_err = f:write(str)
    f:close()
    if not ok then
        -- Errors in io.open have "filename: " prefix,
        -- error in file:write don't, add it.
        return raise (filename..": "..write_err)
    end
    return true
end

--- return the contents of a file as a list of lines
-- @param filename The file path
-- @return file contents as a table
-- @raise error if filename is not a string
function utils.readlines(filename)
    utils.assert_string(1,filename)
    local f,err = io.open(filename,'r')
    if not f then return raise(err) end
    local res = {}
    for line in f:lines() do
        append(res,line)
    end
    f:close()
    return res
end

--- OS functions
-- @section OS-functions

--- execute a shell command and return the output.
-- This function redirects the output to tempfiles and returns the content of those files.
-- @param cmd a shell command
-- @param bin boolean, if true, read output as binary file
-- @return true if successful
-- @return actual return code
-- @return stdout output (string)
-- @return errout output (string)
function utils.executeex(cmd, bin)
    local outfile = os.tmpname()
    local errfile = os.tmpname()

    if is_windows and not outfile:find(':') then
        outfile = os.getenv('TEMP')..outfile
        errfile = os.getenv('TEMP')..errfile
    end
    cmd = cmd .. " > " .. utils.quote_arg(outfile) .. " 2> " .. utils.quote_arg(errfile)

    local success, retcode = utils.execute(cmd)
    local outcontent = utils.readfile(outfile, bin)
    local errcontent = utils.readfile(errfile, bin)
    os.remove(outfile)
    os.remove(errfile)
    return success, retcode, (outcontent or ""), (errcontent or "")
end

--- Quote and escape an argument of a command.
-- Quotes a single (or list of) argument(s) of a command to be passed
-- to `os.execute`, `pl.utils.execute` or `pl.utils.executeex`.
-- @param argument (string or table/list) the argument to quote. If a list then
-- all arguments in the list will be returned as a single string quoted.
-- @return quoted and escaped argument.
-- @usage
-- local options = utils.quote_arg {
--     "-lluacov",
--     "-e",
--     "utils = print(require('pl.utils')._VERSION",
-- }
-- -- returns: -lluacov -e 'utils = print(require('\''pl.utils'\'')._VERSION'
function utils.quote_arg(argument)
    if type(argument) == "table" then
        -- encode an entire table
        local r = {}
        for i, arg in ipairs(argument) do
            r[i] = utils.quote_arg(arg)
        end

        return concat(r, " ")
    end
    -- only a single argument
    if is_windows then
        if argument == "" or argument:find('[ \f\t\v]') then
            -- Need to quote the argument.
            -- Quotes need to be escaped with backslashes;
            -- additionally, backslashes before a quote, escaped or not,
            -- need to be doubled.
            -- See documentation for CommandLineToArgvW Windows function.
            argument = '"' .. argument:gsub([[(\*)"]], [[%1%1\"]]):gsub([[\+$]], "%0%0") .. '"'
        end

        -- os.execute() uses system() C function, which on Windows passes command
        -- to cmd.exe. Escape its special characters.
        return (argument:gsub('["^<>!|&%%]', "^%0"))
    else
        if argument == "" or argument:find('[^a-zA-Z0-9_@%+=:,./-]') then
            -- To quote arguments on posix-like systems use single quotes.
            -- To represent an embedded single quote close quoted string ('),
            -- add escaped quote (\'), open quoted string again (').
            argument = "'" .. argument:gsub("'", [['\'']]) .. "'"
        end

        return argument
    end
end

--- error out of this program gracefully.
-- @param[opt] code The exit code, defaults to -`1` if omitted
-- @param msg The exit message will be sent to `stderr` (will be formatted with the extra parameters)
-- @param ... extra arguments for message's format'
-- @see utils.fprintf
-- @usage utils.quit(-1, "Error '%s' happened", "42")
-- -- is equivalent to
-- utils.quit("Error '%s' happened", "42")  --> Error '42' happened
function utils.quit(code, msg, ...)
    if type(code) == 'string' then
        utils.fprintf(io.stderr, code, msg, ...)
        io.stderr:write('\n')
        code = -1 -- TODO: this is odd, see the test. Which returns 255 as exit code
    elseif msg then
        utils.fprintf(io.stderr, msg, ...)
        io.stderr:write('\n')
    end
    os.exit(code, true)
end


--- String functions
-- @section string-functions

--- escape any Lua 'magic' characters in a string
-- @param s The input string
function utils.escape(s)
    utils.assert_string(1,s)
    return (s:gsub('[%-%.%+%[%]%(%)%$%^%%%?%*]','%%%1'))
end

--- split a string into a list of strings separated by a delimiter.
-- @param s The input string
-- @param re optional A Lua string pattern; defaults to '%s+'
-- @param plain optional If truthy don't use Lua patterns
-- @param n optional maximum number of elements (if there are more, the last will remain un-split)
-- @return a list-like table
-- @raise error if s is not a string
-- @see splitv
function utils.split(s,re,plain,n)
    utils.assert_string(1,s)
    local i1,ls = 1,{}
    if not re then re = '%s+' end
    if re == '' then return {s} end
    while true do
        local i2,i3 = find(s,re,i1,plain)
        if not i2 then
            local last = sub(s,i1)
            if last ~= '' then append(ls,last) end
            if #ls == 1 and ls[1] == '' then
                return {}
            else
                return ls
            end
        end
        append(ls,sub(s,i1,i2-1))
        if n and #ls == n then
            ls[#ls] = sub(s,i1)
            return ls
        end
        i1 = i3+1
    end
end

--- split a string into a number of return values.
-- Identical to `split` but returns multiple sub-strings instead of
-- a single list of sub-strings.
-- @param s the string
-- @param re A Lua string pattern; defaults to '%s+'
-- @param plain don't use Lua patterns
-- @param n optional maximum number of splits
-- @return n values
-- @usage first,next = splitv('user=jane=doe','=', false, 2)
-- assert(first == "user")
-- assert(next == "jane=doe")
-- @see split
function utils.splitv (s,re, plain, n)
    return _unpack(utils.split(s,re, plain, n))
end


--- Functional
-- @section functional


--- 'memoize' a function (cache returned value for next call).
-- This is useful if you have a function which is relatively expensive,
-- but you don't know in advance what values will be required, so
-- building a table upfront is wasteful/impossible.
-- @param func a function that takes exactly one argument (which later serves as the cache key) and returns a single value
-- @return a function taking one argument and returning a single value either from the cache or by running the original input function
function utils.memoize(func)
    local cache = {}
    return function(k)
        local res = cache[k]
        if res == nil then
            res = func(k)
            cache[k] = res
        end
        return res
    end
end


--- associate a function factory with a type.
-- A function factory takes an object of the given type and
-- returns a function for evaluating it
-- @tab mt metatable
-- @func fun a callable that returns a function
function utils.add_function_factory (mt,fun)
    _function_factories[mt] = fun
end

local function _string_lambda(f)
    if f:find '^|' or f:find '_' then
        local args,body = f:match '|([^|]*)|(.+)'
        if f:find '_' then
            args = '_'
            body = f
        else
            if not args then return raise 'bad string lambda' end
        end
        local fstr = 'return function('..args..') return '..body..' end'
        local fn,err = utils.load(fstr)
        if not fn then return raise(err) end
        fn = fn()
        return fn
    else
        return raise 'not a string lambda'
    end
end


--- an anonymous function as a string. This string is either of the form
-- '|args| expression' or is a function of one argument, '_'
-- @param lf function as a string
-- @return a function
-- @function utils.string_lambda
-- @usage
-- string_lambda '|x|x+1' (2) == 3
-- string_lambda '_+1' (2) == 3
utils.string_lambda = utils.memoize(_string_lambda)


--- bind the first argument of the function to a value.
-- @param fn a function of at least two values (may be an operator string)
-- @param p a value
-- @return a function such that f(x) is fn(p,x)
-- @raise same as @{function_arg}
-- @see func.bind1
-- @usage local function f(msg, name)
--   print(msg .. " " .. name)
-- end
--
-- local hello = utils.bind1(f, "Hello")
--
-- print(hello("world"))     --> "Hello world"
-- print(hello("sunshine"))  --> "Hello sunshine"
function utils.bind1 (fn,p)
    fn = utils.function_arg(1,fn)
    return function(...) return fn(p,...) end
end


--- bind the second argument of the function to a value.
-- @param fn a function of at least two values (may be an operator string)
-- @param p a value
-- @return a function such that f(x) is fn(x,p)
-- @raise same as @{function_arg}
-- @usage local function f(a, b, c)
--   print(a .. " " .. b .. " " .. c)
-- end
--
-- local hello = utils.bind1(f, "world")
--
-- print(hello("Hello", "!"))  --> "Hello world !"
-- print(hello("Bye", "?"))    --> "Bye world ?"
function utils.bind2 (fn,p)
    fn = utils.function_arg(1,fn)
    return function(x,...) return fn(x,p,...) end
end




--- Deprecation
-- @section deprecation

do
  -- the default implementation
  local deprecation_func = function(msg, trace)
    if trace then
      warn(msg, "\n", trace)  -- luacheck: ignore
    else
      warn(msg)  -- luacheck: ignore
    end
  end

  --- Sets a deprecation warning function.
  -- An application can override this function to support proper output of
  -- deprecation warnings. The warnings can be generated from libraries or
  -- functions by calling `utils.raise_deprecation`. The default function
  -- will write to the 'warn' system (introduced in Lua 5.4, or the compatibility
  -- function from the `compat` module for earlier versions).
  --
  -- Note: only applications should set/change this function, libraries should not.
  -- @param func a callback with signature: `function(msg, trace)` both arguments are strings, the latter being optional.
  -- @see utils.raise_deprecation
  -- @usage
  -- -- write to the Nginx logs with OpenResty
  -- utils.set_deprecation_func(function(msg, trace)
  --   ngx.log(ngx.WARN, msg, (trace and (" " .. trace) or nil))
  -- end)
  --
  -- -- disable deprecation warnings
  -- utils.set_deprecation_func()
  function utils.set_deprecation_func(func)
    if func == nil then
      deprecation_func = function() end
    else
      utils.assert_arg(1, func, "function")
      deprecation_func = func
    end
  end

  --- raises a deprecation warning.
  -- For options see the usage example below.
  --
  -- Note: the `opts.deprecated_after` field is the last version in which
  -- a feature or option was NOT YET deprecated! Because when writing the code it
  -- is quite often not known in what version the code will land. But the last
  -- released version is usually known.
  -- @param opts options table
  -- @see utils.set_deprecation_func
  -- @usage
  -- warn("@on")   -- enable Lua warnings, they are usually off by default
  --
  -- function stringx.islower(str)
  --   raise_deprecation {
  --     source = "Penlight " .. utils._VERSION,                   -- optional
  --     message = "function 'islower' was renamed to 'is_lower'", -- required
  --     version_removed = "2.0.0",                                -- optional
  --     deprecated_after = "1.2.3",                               -- optional
  --     no_trace = true,                                          -- optional
  --   }
  --   return stringx.is_lower(str)
  -- end
  -- -- output: "[Penlight 1.9.2] function 'islower' was renamed to 'is_lower' (deprecated after 1.2.3, scheduled for removal in 2.0.0)"
  function utils.raise_deprecation(opts)
    utils.assert_arg(1, opts, "table")
    if type(opts.message) ~= "string" then
      error("field 'message' of the options table must be a string", 2)
    end
    local trace
    if not opts.no_trace then
      trace = debug.traceback("", 2):match("[\n%s]*(.-)$")
    end
    local msg
    if opts.deprecated_after and opts.version_removed then
      msg = (" (deprecated after %s, scheduled for removal in %s)"):format(
        tostring(opts.deprecated_after), tostring(opts.version_removed))
    elseif opts.deprecated_after then
      msg = (" (deprecated after %s)"):format(tostring(opts.deprecated_after))
    elseif opts.version_removed then
      msg = (" (scheduled for removal in %s)"):format(tostring(opts.version_removed))
    else
      msg = ""
    end

    msg = opts.message .. msg

    if opts.source then
      msg = "[" .. opts.source .."] " .. msg
    else
      if msg:sub(1,1) == "@" then
        -- in Lua 5.4 "@" prefixed messages are control messages to the warn system
        error("message cannot start with '@'", 2)
      end
    end

    deprecation_func(msg, trace)
  end

end


return utils



end)(require)
V['pl.types'] = (function(require)
---- Dealing with Detailed Type Information

-- Dependencies `pl.utils`
-- @module pl.types

local utils = require 'pl.utils'
local math_ceil = math.ceil
local assert_arg = utils.assert_arg
local types = {}

--- is the object either a function or a callable object?.
-- @param obj Object to check.
function types.is_callable (obj)
    return type(obj) == 'function' or getmetatable(obj) and getmetatable(obj).__call and true
end

--- is the object of the specified type?.
-- If the type is a string, then use type, otherwise compare with metatable.
--
-- NOTE: this function is imported from `utils.is_type`.
-- @param obj An object to check
-- @param tp The expected type
-- @function is_type
-- @see utils.is_type
types.is_type = utils.is_type

local fileMT = io and getmetatable(io.stdout)

--- a string representation of a type.
-- For tables and userdata with metatables, we assume that the metatable has a `_name`
-- field. If the field is not present it will return 'unknown table' or
-- 'unknown userdata'.
-- Lua file objects return the type 'file'.
-- @param obj an object
-- @return a string like 'number', 'table', 'file' or 'List'
function types.type (obj)
    local t = type(obj)
    if t == 'table' or t == 'userdata' then
        local mt = getmetatable(obj)
        if mt == fileMT then
            return 'file'
        elseif mt == nil then
            return t
        else
            -- TODO: the "unknown" is weird, it should just return the type
            return mt._name or "unknown "..t
        end
    else
        return t
    end
end

--- is this number an integer?
-- @param x a number
-- @raise error if x is not a number
-- @return boolean
function types.is_integer (x)
    return math_ceil(x)==x
end

--- Check if the object is "empty".
-- An object is considered empty if it is:
--
-- - `nil`
-- - a table without any items (key-value pairs or indexes)
-- - a string with no content ("")
-- - not a nil/table/string
-- @param o The object to check if it is empty.
-- @param ignore_spaces If the object is a string and this is true the string is
-- considered empty if it only contains spaces.
-- @return `true` if the object is empty, otherwise a falsy value.
function types.is_empty(o, ignore_spaces)
    if o == nil then
        return true
    elseif type(o) == "table" then
        return next(o) == nil
    elseif type(o) == "string" then
        return o == "" or (not not ignore_spaces and (not not o:find("^%s+$")))
    else
        return true
    end
end

local function check_meta (val)
    if type(val) == 'table' then return true end
    return getmetatable(val)
end

--- is an object 'array-like'?
-- An object is array like if:
--
-- - it is a table, or
-- - it has a metatable with `__len` and `__index` methods
--
-- NOTE: since `__len` is 5.2+, on 5.1 is usually returns `false` for userdata
-- @param val any value.
-- @return `true` if the object is array-like, otherwise a falsy value.
function types.is_indexable (val)
    local mt = check_meta(val)
    if mt == true then return true end
    return mt and mt.__len and mt.__index and true
end

--- can an object be iterated over with `pairs`?
-- An object is iterable if:
--
-- - it is a table, or
-- - it has a metatable with a `__pairs` meta method
--
-- NOTE: since `__pairs` is 5.2+, on 5.1 is usually returns `false` for userdata
-- @param val any value.
-- @return `true` if the object is iterable, otherwise a falsy value.
function types.is_iterable (val)
    local mt = check_meta(val)
    if mt == true then return true end
    return mt and mt.__pairs and true
end

--- can an object accept new key/pair values?
-- An object is iterable if:
--
-- - it is a table, or
-- - it has a metatable with a `__newindex` meta method
--
-- @param val any value.
-- @return `true` if the object is writeable, otherwise a falsy value.
function types.is_writeable (val)
    local mt = check_meta(val)
    if mt == true then return true end
    return mt and mt.__newindex and true
end

-- Strings that should evaluate to true.   -- TODO: add on/off ???
local trues = { yes=true, y=true, ["true"]=true, t=true, ["1"]=true }
-- Conditions types should evaluate to true.
local true_types = {
    boolean=function(o, true_strs, check_objs) return o end,
    string=function(o, true_strs, check_objs)
        o = o:lower()
        if trues[o] then
            return true
        end
        -- Check alternative user provided strings.
        for _,v in ipairs(true_strs or {}) do
            if type(v) == "string" and o == v:lower() then
                return true
            end
        end
        return false
    end,
    number=function(o, true_strs, check_objs) return o ~= 0 end,
    table=function(o, true_strs, check_objs) if check_objs and next(o) ~= nil then return true end return false end
}
--- Convert to a boolean value.
-- True values are:
--
-- * boolean: true.
-- * string: 'yes', 'y', 'true', 't', '1' or additional strings specified by `true_strs`.
-- * number: Any non-zero value.
-- * table: Is not empty and `check_objs` is true.
-- * everything else: Is not `nil` and `check_objs` is true.
--
-- @param o The object to evaluate.
-- @param[opt] true_strs optional Additional strings that when matched should evaluate to true. Comparison is case insensitive.
-- This should be a List of strings. E.g. "ja" to support German.
-- @param[opt] check_objs True if objects should be evaluated.
-- @return true if the input evaluates to true, otherwise false.
function types.to_bool(o, true_strs, check_objs)
    local true_func
    if true_strs then
        assert_arg(2, true_strs, "table")
    end
    true_func = true_types[type(o)]
    if true_func then
        return true_func(o, true_strs, check_objs)
    elseif check_objs and o ~= nil then
        return true
    end
    return false
end


return types

end)(require)
V['pl.stringx'] = (function(require)
--- Python-style extended string library.
--
-- see 3.6.1 of the Python reference.
-- If you want to make these available as string methods, then say
-- `stringx.import()` to bring them into the standard `string` table.
--
-- See @{03-strings.md|the Guide}
--
-- Dependencies: `pl.utils`, `pl.types`
-- @module pl.stringx
local utils = require 'pl.utils'
local is_callable = require 'pl.types'.is_callable
local string = string
local find = string.find
local type,setmetatable,ipairs = type,setmetatable,ipairs
local error = error
local gsub = string.gsub
local rep = string.rep
local sub = string.sub
local reverse = string.reverse
local concat = table.concat
local append = table.insert
local remove = table.remove
local escape = utils.escape
local ceil, max = math.ceil, math.max
local assert_arg,usplit = utils.assert_arg,utils.split
local lstrip
local unpack = utils.unpack
local pack = utils.pack

local function assert_string (n,s)
    assert_arg(n,s,'string')
end

local function non_empty(s)
    return #s > 0
end

local function assert_nonempty_string(n,s)
    assert_arg(n,s,'string',non_empty,'must be a non-empty string')
end

local function makelist(l)
    return setmetatable(l, require('pl.List'))
end

local stringx = {}

------------------
-- String Predicates
-- @section predicates

--- does s only contain alphabetic characters?
-- @string s a string
function stringx.isalpha(s)
    assert_string(1,s)
    return find(s,'^%a+$') == 1
end

--- does s only contain digits?
-- @string s a string
function stringx.isdigit(s)
    assert_string(1,s)
    return find(s,'^%d+$') == 1
end

--- does s only contain alphanumeric characters?
-- @string s a string
function stringx.isalnum(s)
    assert_string(1,s)
    return find(s,'^%w+$') == 1
end

--- does s only contain whitespace?
-- Matches on pattern '%s' so matches space, newline, tabs, etc.
-- @string s a string
function stringx.isspace(s)
    assert_string(1,s)
    return find(s,'^%s+$') == 1
end

--- does s only contain lower case characters?
-- @string s a string
function stringx.islower(s)
    assert_string(1,s)
    return find(s,'^[%l%s]+$') == 1
end

--- does s only contain upper case characters?
-- @string s a string
function stringx.isupper(s)
    assert_string(1,s)
    return find(s,'^[%u%s]+$') == 1
end

local function raw_startswith(s, prefix)
    return find(s,prefix,1,true) == 1
end

local function raw_endswith(s, suffix)
    return #s >= #suffix and find(s, suffix, #s-#suffix+1, true) and true or false
end

local function test_affixes(s, affixes, fn)
    if type(affixes) == 'string' then
        return fn(s,affixes)
    elseif type(affixes) == 'table' then
        for _,affix in ipairs(affixes) do
            if fn(s,affix) then return true end
        end
        return false
    else
        error(("argument #2 expected a 'string' or a 'table', got a '%s'"):format(type(affixes)))
    end
end

--- does s start with prefix or one of prefixes?
-- @string s a string
-- @param prefix a string or an array of strings
function stringx.startswith(s,prefix)
    assert_string(1,s)
    return test_affixes(s,prefix,raw_startswith)
end

--- does s end with suffix or one of suffixes?
-- @string s a string
-- @param suffix a string or an array of strings
function stringx.endswith(s,suffix)
    assert_string(1,s)
    return test_affixes(s,suffix,raw_endswith)
end

--- Strings and Lists
-- @section lists

--- concatenate the strings using this string as a delimiter.
-- Note that the arguments are reversed from `string.concat`.
-- @string s the string
-- @param seq a table of strings or numbers
-- @usage stringx.join(' ', {1,2,3}) == '1 2 3'
function stringx.join(s,seq)
    assert_string(1,s)
    return concat(seq,s)
end

--- Split a string into a list of lines.
-- `"\r"`, `"\n"`, and `"\r\n"` are considered line ends.
-- They are not included in the lines unless `keepends` is passed.
-- Terminal line end does not produce an extra line.
-- Splitting an empty string results in an empty list.
-- @string s the string.
-- @bool[opt] keep_ends include line ends.
-- @return List of lines
function stringx.splitlines(s, keep_ends)
    assert_string(1, s)
    local res = {}
    local pos = 1
    while true do
        local line_end_pos = find(s, '[\r\n]', pos)
        if not line_end_pos then
            break
        end

        local line_end = sub(s, line_end_pos, line_end_pos)
        if line_end == '\r' and sub(s, line_end_pos + 1, line_end_pos + 1) == '\n' then
            line_end = '\r\n'
        end

        local line = sub(s, pos, line_end_pos - 1)
        if keep_ends then
            line = line .. line_end
        end
        append(res, line)

        pos = line_end_pos + #line_end
    end

    if pos <= #s then
        append(res, sub(s, pos))
    end
    return makelist(res)
end

--- split a string into a list of strings using a delimiter.
-- @function split
-- @string s the string
-- @string[opt] re a delimiter (defaults to whitespace)
-- @int[opt] n maximum number of results
-- @return List
-- @usage #(stringx.split('one two')) == 2
-- @usage stringx.split('one,two,three', ',') == List{'one','two','three'}
-- @usage stringx.split('one,two,three', ',', 2) == List{'one','two,three'}
function stringx.split(s,re,n)
    assert_string(1,s)
    local plain = true
    if not re then -- default spaces
        s = lstrip(s)
        plain = false
    end
    local res = usplit(s,re,plain,n)
    if re and re ~= '' and
       find(s,re,-#re,true) and
       (n or math.huge) > #res then
        res[#res+1] = ""
    end
    return makelist(res)
end

--- replace all tabs in s with tabsize spaces. If not specified, tabsize defaults to 8.
-- Tab stops will be honored.
-- @string s the string
-- @int tabsize[opt=8] number of spaces to expand each tab
-- @return expanded string
-- @usage stringx.expandtabs('\tone,two,three', 4)   == '    one,two,three'
-- @usage stringx.expandtabs('  \tone,two,three', 4) == '    one,two,three'
function stringx.expandtabs(s,tabsize)
  assert_string(1,s)
  tabsize = tabsize or 8
  return (s:gsub("([^\t\r\n]*)\t", function(before_tab)
      if tabsize == 0 then
        return before_tab
      else
        return before_tab .. (" "):rep(tabsize - #before_tab % tabsize)
      end
    end))
end

--- Finding and Replacing
-- @section find

local function _find_all(s,sub,first,last,allow_overlap)
    first = first or 1
    last = last or #s
    if sub == '' then return last+1,last-first+1 end
    local i1,i2 = find(s,sub,first,true)
    local res
    local k = 0
    while i1 do
        if last and i2 > last then break end
        res = i1
        k = k + 1
        if allow_overlap then
            i1,i2 = find(s,sub,i1+1,true)
        else
            i1,i2 = find(s,sub,i2+1,true)
        end
    end
    return res,k
end

--- find index of first instance of sub in s from the left.
-- @string s the string
-- @string sub substring
-- @int[opt] first first index
-- @int[opt] last last index
-- @return start index, or nil if not found
function stringx.lfind(s,sub,first,last)
    assert_string(1,s)
    assert_string(2,sub)
    local i1, i2 = find(s,sub,first,true)

    if i1 and (not last or i2 <= last) then
        return i1
    else
        return nil
    end
end

--- find index of first instance of sub in s from the right.
-- @string s the string
-- @string sub substring
-- @int[opt] first first index
-- @int[opt] last last index
-- @return start index, or nil if not found
function stringx.rfind(s,sub,first,last)
    assert_string(1,s)
    assert_string(2,sub)
    return (_find_all(s,sub,first,last,true))
end

--- replace up to n instances of old by new in the string s.
-- If n is not present, replace all instances.
-- @string s the string
-- @string old the target substring
-- @string new the substitution
-- @int[opt] n optional maximum number of substitutions
-- @return result string
function stringx.replace(s,old,new,n)
    assert_string(1,s)
    assert_string(2,old)
    assert_string(3,new)
    return (gsub(s,escape(old),new:gsub('%%','%%%%'),n))
end

--- count all instances of substring in string.
-- @string s the string
-- @string sub substring
-- @bool[opt] allow_overlap allow matches to overlap
-- @usage
-- assert(stringx.count('banana', 'ana') == 1)
-- assert(stringx.count('banana', 'ana', true) == 2)
function stringx.count(s,sub,allow_overlap)
    assert_string(1,s)
    local _,k = _find_all(s,sub,1,false,allow_overlap)
    return k
end

--- Stripping and Justifying
-- @section strip

local function _just(s,w,ch,left,right)
    local n = #s
    if w > n then
        if not ch then ch = ' ' end
        local f1,f2
        if left and right then
            local rn = ceil((w-n)/2)
            local ln = w - n - rn
            f1 = rep(ch,ln)
            f2 = rep(ch,rn)
        elseif right then
            f1 = rep(ch,w-n)
            f2 = ''
        else
            f2 = rep(ch,w-n)
            f1 = ''
        end
        return f1..s..f2
    else
        return s
    end
end

--- left-justify s with width w.
-- @string s the string
-- @int w width of justification
-- @string[opt=' '] ch padding character
-- @usage stringx.ljust('hello', 10, '*') == '*****hello'
function stringx.ljust(s,w,ch)
    assert_string(1,s)
    assert_arg(2,w,'number')
    return _just(s,w,ch,true,false)
end

--- right-justify s with width w.
-- @string s the string
-- @int w width of justification
-- @string[opt=' '] ch padding character
-- @usage stringx.rjust('hello', 10, '*') == 'hello*****'
function stringx.rjust(s,w,ch)
    assert_string(1,s)
    assert_arg(2,w,'number')
    return _just(s,w,ch,false,true)
end

--- center-justify s with width w.
-- @string s the string
-- @int w width of justification
-- @string[opt=' '] ch padding character
-- @usage stringx.center('hello', 10, '*') == '**hello***'
function stringx.center(s,w,ch)
    assert_string(1,s)
    assert_arg(2,w,'number')
    return _just(s,w,ch,true,true)
end

local function _strip(s,left,right,chrs)
    if not chrs then
        chrs = '%s'
    else
        chrs = '['..escape(chrs)..']'
    end
    local f = 1
    local t
    if left then
        local i1,i2 = find(s,'^'..chrs..'*')
        if i2 >= i1 then
            f = i2+1
        end
    end
    if right then
        if #s < 200 then
            local i1,i2 = find(s,chrs..'*$',f)
            if i2 >= i1 then
                t = i1-1
            end
        else
            local rs = reverse(s)
            local i1,i2 = find(rs, '^'..chrs..'*')
            if i2 >= i1 then
                t = -i2-1
            end
        end
    end
    return sub(s,f,t)
end

--- trim any characters on the left of s.
-- @string s the string
-- @string[opt='%s'] chrs default any whitespace character,
-- but can be a string of characters to be trimmed
function stringx.lstrip(s,chrs)
    assert_string(1,s)
    return _strip(s,true,false,chrs)
end
lstrip = stringx.lstrip

--- trim any characters on the right of s.
-- @string s the string
-- @string[opt='%s'] chrs default any whitespace character,
-- but can be a string of characters to be trimmed
function stringx.rstrip(s,chrs)
    assert_string(1,s)
    return _strip(s,false,true,chrs)
end

--- trim any characters on both left and right of s.
-- @string s the string
-- @string[opt='%s'] chrs default any whitespace character,
-- but can be a string of characters to be trimmed
-- @usage stringx.strip('  --== Hello ==--  ', "- =")  --> 'Hello'
function stringx.strip(s,chrs)
    assert_string(1,s)
    return _strip(s,true,true,chrs)
end

--- Partitioning Strings
-- @section partitioning

--- split a string using a pattern. Note that at least one value will be returned!
-- @string s the string
-- @string[opt='%s'] re a Lua string pattern (defaults to whitespace)
-- @return the parts of the string
-- @usage  a,b = line:splitv('=')
-- @see utils.splitv
function stringx.splitv(s,re)
    assert_string(1,s)
    return utils.splitv(s,re)
end

-- The partition functions split a string using a delimiter into three parts:
-- the part before, the delimiter itself, and the part afterwards
local function _partition(p,delim,fn)
    local i1,i2 = fn(p,delim)
    if not i1 or i1 == -1 then
        return p,'',''
    else
        if not i2 then i2 = i1 end
        return sub(p,1,i1-1),sub(p,i1,i2),sub(p,i2+1)
    end
end

--- partition the string using first occurrence of a delimiter
-- @string s the string
-- @string ch delimiter (match as plain string, no patterns)
-- @return part before ch
-- @return ch
-- @return part after ch
-- @usage {stringx.partition('a,b,c', ','))} == {'a', ',', 'b,c'}
-- @usage {stringx.partition('abc', 'x'))} == {'abc', '', ''}
function stringx.partition(s,ch)
    assert_string(1,s)
    assert_nonempty_string(2,ch)
    return _partition(s,ch,stringx.lfind)
end

--- partition the string p using last occurrence of a delimiter
-- @string s the string
-- @string ch delimiter (match as plain string, no patterns)
-- @return part before ch
-- @return ch
-- @return part after ch
-- @usage {stringx.rpartition('a,b,c', ','))} == {'a,b', ',', 'c'}
-- @usage {stringx.rpartition('abc', 'x'))} == {'', '', 'abc'}
function stringx.rpartition(s,ch)
    assert_string(1,s)
    assert_nonempty_string(2,ch)
    local a,b,c = _partition(s,ch,stringx.rfind)
    if a == s then -- no match found
        return c,b,a
    end
    return a,b,c
end

--- return the 'character' at the index.
-- @string s the string
-- @int idx an index (can be negative)
-- @return a substring of length 1 if successful, empty string otherwise.
function stringx.at(s,idx)
    assert_string(1,s)
    assert_arg(2,idx,'number')
    return sub(s,idx,idx)
end


--- Text handling
-- @section text


--- indent a multiline string.
-- @tparam string s the (multiline) string
-- @tparam integer n the size of the indent
-- @tparam[opt=' '] string ch the character to use when indenting
-- @return indented string
function stringx.indent (s,n,ch)
  assert_arg(1,s,'string')
  assert_arg(2,n,'number')
  local lines = usplit(s ,'\n')
  local prefix = string.rep(ch or ' ',n)
  for i, line in ipairs(lines) do
    lines[i] = prefix..line
  end
  return concat(lines,'\n')..'\n'
end


--- dedent a multiline string by removing any initial indent.
-- useful when working with [[..]] strings.
-- Empty lines are ignored.
-- @tparam string s the (multiline) string
-- @return a string with initial indent zero.
-- @usage
-- local s = dedent [[
--          One
--
--        Two
--
--      Three
-- ]]
-- assert(s == [[
--     One
--
--   Two
--
-- Three
-- ]])
function stringx.dedent (s)
  assert_arg(1,s,'string')
  local lst = usplit(s,'\n')
  if #lst>0 then
    local ind_size = math.huge
    for i, line in ipairs(lst) do
      local i1, i2 = lst[i]:find('^%s*[^%s]')
      if i1 and i2 < ind_size then
        ind_size = i2
      end
    end
    for i, line in ipairs(lst) do
      lst[i] = lst[i]:sub(ind_size, -1)
    end
  end
  return concat(lst,'\n')..'\n'
end



do
  local buildline = function(words, size, breaklong)
    -- if overflow is set, a word longer than size, will overflow the size
    -- otherwise it will be chopped in line-length pieces
    local line = {}
    if #words[1] > size then
      -- word longer than line
      if not breaklong then
        line[1] = words[1]
        remove(words, 1)
      else
        line[1] = words[1]:sub(1, size)
        words[1] = words[1]:sub(size + 1, -1)
      end
    else
      local len = 0
      while words[1] and (len + #words[1] <= size) or
            (len == 0 and #words[1] == size) do
        if words[1] ~= "" then
          line[#line+1] = words[1]
          len = len + #words[1] + 1
        end
        remove(words, 1)
      end
    end
    return stringx.strip(concat(line, " ")), words
  end

  --- format a paragraph into lines so that they fit into a line width.
  -- It will not break long words by default, so lines can be over the length
  -- to that extent.
  -- @tparam string s the string to format
  -- @tparam[opt=70] integer width the margin width
  -- @tparam[opt=false] boolean breaklong if truthy, words longer than the width given will be forced split.
  -- @return a list of lines (List object), use `fill` to return a string instead of a `List`.
  -- @see pl.List
  -- @see fill
  stringx.wrap = function(s, width, breaklong)
    s = s:gsub('\n',' ') -- remove line breaks
    s = stringx.strip(s) -- remove leading/trailing whitespace
    if s == "" then
      return { "" }
    end
    width = width or 70
    local out = {}
    local words = usplit(s, "%s")
    while words[1] do
      out[#out+1], words = buildline(words, width, breaklong)
    end
    return makelist(out)
  end
end

--- format a paragraph so that it fits into a line width.
-- @tparam string s the string to format
-- @tparam[opt=70] integer width the margin width
-- @tparam[opt=false] boolean breaklong if truthy, words longer than the width given will be forced split.
-- @return a string, use `wrap` to return a list of lines instead of a string.
-- @see wrap
function stringx.fill (s,width,breaklong)
  return concat(stringx.wrap(s,width,breaklong),'\n') .. '\n'
end

--- Template
-- @section Template


local function _substitute(s,tbl,safe)
  local subst
  if is_callable(tbl) then
    subst = tbl
  else
    function subst(f)
      local s = tbl[f]
      if not s then
        if safe then
          return f
        else
          error("not present in table "..f)
        end
      else
        return s
      end
    end
  end
  local res = gsub(s,'%${([%w_]+)}',subst)
  return (gsub(res,'%$([%w_]+)',subst))
end



local Template = {}
stringx.Template = Template
Template.__index = Template
setmetatable(Template, {
  __call = function(obj,tmpl)
    return Template.new(tmpl)
  end
})

--- Creates a new Template class.
-- This is a shortcut to `Template.new(tmpl)`.
-- @tparam string tmpl the template string
-- @function Template
-- @treturn Template
function Template.new(tmpl)
  assert_arg(1,tmpl,'string')
  local res = {}
  res.tmpl = tmpl
  setmetatable(res,Template)
  return res
end

--- substitute values into a template, throwing an error.
-- This will throw an error if no name is found.
-- @tparam table tbl a table of name-value pairs.
-- @return string with place holders substituted
function Template:substitute(tbl)
  assert_arg(1,tbl,'table')
  return _substitute(self.tmpl,tbl,false)
end

--- substitute values into a template.
-- This version just passes unknown names through.
-- @tparam table tbl a table of name-value pairs.
-- @return string with place holders substituted
function Template:safe_substitute(tbl)
  assert_arg(1,tbl,'table')
  return _substitute(self.tmpl,tbl,true)
end

--- substitute values into a template, preserving indentation. <br>
-- If the value is a multiline string _or_ a template, it will insert
-- the lines at the correct indentation. <br>
-- Furthermore, if a template, then that template will be substituted
-- using the same table.
-- @tparam table tbl a table of name-value pairs.
-- @return string with place holders substituted
function Template:indent_substitute(tbl)
  assert_arg(1,tbl,'table')
  if not self.strings then
    self.strings = usplit(self.tmpl,'\n')
  end

  -- the idea is to substitute line by line, grabbing any spaces as
  -- well as the $var. If the value to be substituted contains newlines,
  -- then we split that into lines and adjust the indent before inserting.
  local function subst(line)
    return line:gsub('(%s*)%$([%w_]+)',function(sp,f)
      local subtmpl
      local s = tbl[f]
      if not s then error("not present in table "..f) end
      if getmetatable(s) == Template then
        subtmpl = s
        s = s.tmpl
      else
        s = tostring(s)
      end
      if s:find '\n' then
        local lines = usplit(s, '\n')
        for i, line in ipairs(lines) do
          lines[i] = sp..line
        end
        s = concat(lines, '\n') .. '\n'
      end
      if subtmpl then
        return _substitute(s, tbl)
      else
        return s
      end
    end)
  end

  local lines = {}
  for i, line in ipairs(self.strings) do
    lines[i] = subst(line)
  end
  return concat(lines,'\n')..'\n'
end



--- Miscellaneous
-- @section misc

--- return an iterator over all lines in a string
-- @string s the string
-- @return an iterator
-- @usage
-- local line_no = 1
-- for line in stringx.lines(some_text) do
--   print(line_no, line)
--   line_no = line_no + 1
-- end
function stringx.lines(s)
    assert_string(1,s)
    if not s:find '\n$' then s = s..'\n' end
    return s:gmatch('([^\n]*)\n')
end

--- initial word letters uppercase ('title case').
-- Here 'words' mean chunks of non-space characters.
-- @string s the string
-- @return a string with each word's first letter uppercase
-- @usage stringx.title("hello world") == "Hello World")
function stringx.title(s)
    assert_string(1,s)
    return (s:gsub('(%S)(%S*)',function(f,r)
        return f:upper()..r:lower()
    end))
end

stringx.capitalize = stringx.title

do
  local ellipsis = '...'
  local n_ellipsis = #ellipsis

  --- Return a shortened version of a string.
  -- Fits string within w characters. Removed characters are marked with ellipsis.
  -- @string s the string
  -- @int w the maximum size allowed
  -- @bool tail true if we want to show the end of the string (head otherwise)
  -- @usage ('1234567890'):shorten(8) == '12345...'
  -- @usage ('1234567890'):shorten(8, true) == '...67890'
  -- @usage ('1234567890'):shorten(20) == '1234567890'
  function stringx.shorten(s,w,tail)
      assert_string(1,s)
      if #s > w then
          if w < n_ellipsis then return ellipsis:sub(1,w) end
          if tail then
              local i = #s - w + 1 + n_ellipsis
              return ellipsis .. s:sub(i)
          else
              return s:sub(1,w-n_ellipsis) .. ellipsis
          end
      end
      return s
  end
end


do
  -- Utility function that finds any patterns that match a long string's an open or close.
  -- Note that having this function use the least number of equal signs that is possible is a harder algorithm to come up with.
  -- Right now, it simply returns the greatest number of them found.
  -- @param s The string
  -- @return 'nil' if not found. If found, the maximum number of equal signs found within all matches.
  local function has_lquote(s)
      local lstring_pat = '([%[%]])(=*)%1'
      local equals, new_equals, _
      local finish = 1
      repeat
          _, finish, _, new_equals = s:find(lstring_pat, finish)
          if new_equals then
              equals = max(equals or 0, #new_equals)
          end
      until not new_equals

      return equals
  end

  --- Quote the given string and preserve any control or escape characters, such that reloading the string in Lua returns the same result.
  -- @param s The string to be quoted.
  -- @return The quoted string.
  function stringx.quote_string(s)
      assert_string(1,s)
      -- Find out if there are any embedded long-quote sequences that may cause issues.
      -- This is important when strings are embedded within strings, like when serializing.
      -- Append a closing bracket to catch unfinished long-quote sequences at the end of the string.
      local equal_signs = has_lquote(s .. "]")

      -- Note that strings containing "\r" can't be quoted using long brackets
      -- as Lua lexer converts all newlines to "\n" within long strings.
      if (s:find("\n") or equal_signs) and not s:find("\r") then
          -- If there is an embedded sequence that matches a long quote, then
          -- find the one with the maximum number of = signs and add one to that number.
          equal_signs = ("="):rep((equal_signs or -1) + 1)
          -- Long strings strip out leading newline. We want to retain that, when quoting.
          if s:find("^\n") then s = "\n" .. s end
          local lbracket, rbracket =
              "[" .. equal_signs .. "[",
              "]" .. equal_signs .. "]"
          s = lbracket .. s .. rbracket
      else
          -- Escape funny stuff. Lua 5.1 does not handle "\r" correctly.
          s = ("%q"):format(s):gsub("\r", "\\r")
      end
      return s
  end
end


--- Python-style formatting operator.
-- Calling `text.format_operator()` overloads the % operator for strings to give
-- Python/Ruby style formatted output.
-- This is extended to also do template-like substitution for map-like data.
--
-- Note this goes further than the original, and will allow these cases:
--
-- 1. a single value
-- 2. a list of values
-- 3. a map of var=value pairs
-- 4. a function, as in gsub
--
-- For the second two cases, it uses $-variable substitution.
--
-- When called, this function will monkey-patch the global `string` metatable by
-- adding a `__mod` method.
--
-- See <a href="http://lua-users.org/wiki/StringInterpolation">the lua-users wiki</a>
--
-- @usage
-- require 'pl.text'.format_operator()
-- local out1 = '%s = %5.3f' % {'PI',math.pi}                   --> 'PI = 3.142'
-- local out2 = '$name = $value' % {name='dog',value='Pluto'}   --> 'dog = Pluto'
function stringx.format_operator()

  local format = string.format

  -- a more forgiving version of string.format, which applies
  -- tostring() to any value with a %s format.
  local function formatx (fmt,...)
    local args = pack(...)
    local i = 1
    for p in fmt:gmatch('%%.') do
      if p == '%s' and type(args[i]) ~= 'string' then
        args[i] = tostring(args[i])
      end
      i = i + 1
    end
    return format(fmt,unpack(args))
  end

  local function basic_subst(s,t)
    return (s:gsub('%$([%w_]+)',t))
  end

  getmetatable("").__mod = function(a, b)
    if b == nil then
      return a
    elseif type(b) == "table" and getmetatable(b) == nil then
      if #b == 0 then -- assume a map-like table
        return _substitute(a,b,true)
      else
        return formatx(a,unpack(b))
      end
    elseif type(b) == 'function' then
      return basic_subst(a,b)
    else
      return formatx(a,b)
    end
  end
end

--- import the stringx functions into the global string (meta)table
function stringx.import()
    utils.import(stringx,string)
end

return stringx

end)(require)
V['pl.tablex'] = (function(require)
--- Extended operations on Lua tables.
--
-- See @{02-arrays.md.Useful_Operations_on_Tables|the Guide}
--
-- Dependencies: `pl.utils`, `pl.types`
-- @module pl.tablex
local utils = require ('pl.utils')
local types = require ('pl.types')
local getmetatable,setmetatable,require = getmetatable,setmetatable,require
local tsort,append,remove = table.sort,table.insert,table.remove
local min = math.min
local pairs,type,unpack,select,tostring = pairs,type,utils.unpack,select,tostring
local function_arg = utils.function_arg
local assert_arg = utils.assert_arg

local tablex = {}

-- generally, functions that make copies of tables try to preserve the metatable.
-- However, when the source has no obvious type, then we attach appropriate metatables
-- like List, Map, etc to the result.
local function setmeta (res,tbl,pl_class)
    local mt = getmetatable(tbl) or pl_class and require('pl.' .. pl_class)
    return mt and setmetatable(res, mt) or res
end

local function makelist(l)
    return setmetatable(l, require('pl.List'))
end

local function makemap(m)
    return setmetatable(m, require('pl.Map'))
end

local function complain (idx,msg)
    error(('argument %d is not %s'):format(idx,msg),3)
end

local function assert_arg_indexable (idx,val)
    if not types.is_indexable(val) then
        complain(idx,"indexable")
    end
end

local function assert_arg_iterable (idx,val)
    if not types.is_iterable(val) then
        complain(idx,"iterable")
    end
end

local function assert_arg_writeable (idx,val)
    if not types.is_writeable(val) then
        complain(idx,"writeable")
    end
end

--- copy a table into another, in-place.
-- @within Copying
-- @tab t1 destination table
-- @tab t2 source (actually any iterable object)
-- @return first table
function tablex.update (t1,t2)
    assert_arg_writeable(1,t1)
    assert_arg_iterable(2,t2)
    for k,v in pairs(t2) do
        t1[k] = v
    end
    return t1
end

--- total number of elements in this table.
-- Note that this is distinct from `#t`, which is the number
-- of values in the array part; this value will always
-- be greater or equal. The difference gives the size of
-- the hash part, for practical purposes. Works for any
-- object with a __pairs metamethod.
-- @tab t a table
-- @return the size
function tablex.size (t)
    assert_arg_iterable(1,t)
    local i = 0
    for k in pairs(t) do i = i + 1 end
    return i
end

--- make a shallow copy of a table
-- @within Copying
-- @tab t an iterable source
-- @return new table
function tablex.copy (t)
    assert_arg_iterable(1,t)
    local res = {}
    for k,v in pairs(t) do
        res[k] = v
    end
    return res
end

local function cycle_aware_copy(t, cache)
    if type(t) ~= 'table' then return t end
    if cache[t] then return cache[t] end
    assert_arg_iterable(1,t)
    local res = {}
    cache[t] = res
    local mt = getmetatable(t)
    for k,v in pairs(t) do
        local kk = cycle_aware_copy(k, cache)
        local vv = cycle_aware_copy(v, cache)
        res[kk] = vv
    end
    setmetatable(res,mt)
    return res
end

--- make a deep copy of a table, recursively copying all the keys and fields.
-- This supports cycles in tables; cycles will be reproduced in the copy.
-- This will also set the copied table's metatable to that of the original.
-- @within Copying
-- @tab t A table
-- @return new table
function tablex.deepcopy(t)
    return cycle_aware_copy(t,{})
end

local abs = math.abs

local function cycle_aware_compare(t1,t2,ignore_mt,eps,cache)
    if cache[t1] and cache[t1][t2] then return true end
    local ty1 = type(t1)
    local ty2 = type(t2)
    if ty1 ~= ty2 then return false end
    -- non-table types can be directly compared
    if ty1 ~= 'table' then
        if ty1 == 'number' and eps then return abs(t1-t2) < eps end
        return t1 == t2
    end
    -- as well as tables which have the metamethod __eq
    local mt = getmetatable(t1)
    if not ignore_mt and mt and mt.__eq then return t1 == t2 end
    for k1 in pairs(t1) do
        if t2[k1]==nil then return false end
    end
    for k2 in pairs(t2) do
        if t1[k2]==nil then return false end
    end
    cache[t1] = cache[t1] or {}
    cache[t1][t2] = true
    for k1,v1 in pairs(t1) do
        local v2 = t2[k1]
        if not cycle_aware_compare(v1,v2,ignore_mt,eps,cache) then return false end
    end
    return true
end

--- compare two values.
-- if they are tables, then compare their keys and fields recursively.
-- @within Comparing
-- @param t1 A value
-- @param t2 A value
-- @bool[opt] ignore_mt if true, ignore __eq metamethod (default false)
-- @number[opt] eps if defined, then used for any number comparisons
-- @return true or false
function tablex.deepcompare(t1,t2,ignore_mt,eps)
    return cycle_aware_compare(t1,t2,ignore_mt,eps,{})
end

--- compare two arrays using a predicate.
-- @within Comparing
-- @array t1 an array
-- @array t2 an array
-- @func cmp A comparison function; `bool = cmp(t1_value, t2_value)`
-- @return true or false
-- @usage
-- assert(tablex.compare({ 1, 2, 3 }, { 1, 2, 3 }, "=="))
--
-- assert(tablex.compare(
--    {1,2,3, hello = "world"},  -- fields are not compared!
--    {1,2,3}, function(v1, v2) return v1 == v2 end)
function tablex.compare (t1,t2,cmp)
    assert_arg_indexable(1,t1)
    assert_arg_indexable(2,t2)
    if #t1 ~= #t2 then return false end
    cmp = function_arg(3,cmp)
    for k = 1,#t1 do
        if not cmp(t1[k],t2[k]) then return false end
    end
    return true
end

--- compare two list-like tables using an optional predicate, without regard for element order.
-- @within Comparing
-- @array t1 a list-like table
-- @array t2 a list-like table
-- @param cmp A comparison function (may be nil)
function tablex.compare_no_order (t1,t2,cmp)
    assert_arg_indexable(1,t1)
    assert_arg_indexable(2,t2)
    if cmp then cmp = function_arg(3,cmp) end
    if #t1 ~= #t2 then return false end
    local visited = {}
    for i = 1,#t1 do
        local val = t1[i]
        local gotcha
        for j = 1,#t2 do
            if not visited[j] then
                local match
                if cmp then match = cmp(val,t2[j]) else match = val == t2[j] end
                if match then
                    gotcha = j
                    break
                end
            end
        end
        if not gotcha then return false end
        visited[gotcha] = true
    end
    return true
end


--- return the index of a value in a list.
-- Like string.find, there is an optional index to start searching,
-- which can be negative.
-- @within Finding
-- @array t A list-like table
-- @param val A value
-- @int idx index to start; -1 means last element,etc (default 1)
-- @return index of value or nil if not found
-- @usage find({10,20,30},20) == 2
-- @usage find({'a','b','a','c'},'a',2) == 3
function tablex.find(t,val,idx)
    assert_arg_indexable(1,t)
    idx = idx or 1
    if idx < 0 then idx = #t + idx + 1 end
    for i = idx,#t do
        if t[i] == val then return i end
    end
    return nil
end

--- return the index of a value in a list, searching from the end.
-- Like string.find, there is an optional index to start searching,
-- which can be negative.
-- @within Finding
-- @array t A list-like table
-- @param val A value
-- @param idx index to start; -1 means last element,etc (default `#t`)
-- @return index of value or nil if not found
-- @usage rfind({10,10,10},10) == 3
function tablex.rfind(t,val,idx)
    assert_arg_indexable(1,t)
    idx = idx or #t
    if idx < 0 then idx = #t + idx + 1 end
    for i = idx,1,-1 do
        if t[i] == val then return i end
    end
    return nil
end


--- return the index (or key) of a value in a table using a comparison function.
--
-- *NOTE*: the 2nd return value of this function, the value returned
-- by the comparison function, has a limitation that it cannot be `false`.
-- Because if it is, then it indicates the comparison failed, and the
-- function will continue the search. See examples.
-- @within Finding
-- @tab t A table
-- @func cmp A comparison function
-- @param arg an optional second argument to the function
-- @return index of value, or nil if not found
-- @return value returned by comparison function (cannot be `false`!)
-- @usage
-- -- using an operator
-- local lst = { "Rudolph", true, false, 15 }
-- local idx, cmp_result = tablex.rfind(lst, "==", "Rudolph")
-- assert(idx == 1)
-- assert(cmp_result == true)
--
-- local idx, cmp_result = tablex.rfind(lst, "==", false)
-- assert(idx == 3)
-- assert(cmp_result == true)       -- looking up 'false' works!
--
-- -- using a function returning the value looked up
-- local cmp = function(v1, v2) return v1 == v2 and v2 end
-- local idx, cmp_result = tablex.rfind(lst, cmp, "Rudolph")
-- assert(idx == 1)
-- assert(cmp_result == "Rudolph")  -- the value is returned
--
-- -- NOTE: this fails, since 'false' cannot be returned!
-- local idx, cmp_result = tablex.rfind(lst, cmp, false)
-- assert(idx == nil)               -- looking up 'false' failed!
-- assert(cmp_result == nil)
function tablex.find_if(t,cmp,arg)
    assert_arg_iterable(1,t)
    cmp = function_arg(2,cmp)
    for k,v in pairs(t) do
        local c = cmp(v,arg)
        if c then return k,c end
    end
    return nil
end

--- return a list of all values in a table indexed by another list.
-- @tab tbl a table
-- @array idx an index table (a list of keys)
-- @return a list-like table
-- @usage index_by({10,20,30,40},{2,4}) == {20,40}
-- @usage index_by({one=1,two=2,three=3},{'one','three'}) == {1,3}
function tablex.index_by(tbl,idx)
    assert_arg_indexable(1,tbl)
    assert_arg_indexable(2,idx)
    local res = {}
    for i = 1,#idx do
        res[i] = tbl[idx[i]]
    end
    return setmeta(res,tbl,'List')
end

--- apply a function to all values of a table.
-- This returns a table of the results.
-- Any extra arguments are passed to the function.
-- @within MappingAndFiltering
-- @func fun A function that takes at least one argument
-- @tab t A table
-- @param ... optional arguments
-- @usage map(function(v) return v*v end, {10,20,30,fred=2}) is {100,400,900,fred=4}
function tablex.map(fun,t,...)
    assert_arg_iterable(1,t)
    fun = function_arg(1,fun)
    local res = {}
    for k,v in pairs(t) do
        res[k] = fun(v,...)
    end
    return setmeta(res,t)
end

--- apply a function to all values of a list.
-- This returns a table of the results.
-- Any extra arguments are passed to the function.
-- @within MappingAndFiltering
-- @func fun A function that takes at least one argument
-- @array t a table (applies to array part)
-- @param ... optional arguments
-- @return a list-like table
-- @usage imap(function(v) return v*v end, {10,20,30,fred=2}) is {100,400,900}
function tablex.imap(fun,t,...)
    assert_arg_indexable(1,t)
    fun = function_arg(1,fun)
    local res = {}
    for i = 1,#t do
        res[i] = fun(t[i],...) or false
    end
    return setmeta(res,t,'List')
end

--- apply a named method to values from a table.
-- @within MappingAndFiltering
-- @string name the method name
-- @array t a list-like table
-- @param ... any extra arguments to the method
-- @return a `List` with the results of the method (1st result only)
-- @usage
-- local Car = {}
-- Car.__index = Car
-- function Car.new(car)
--   return setmetatable(car or {}, Car)
-- end
-- Car.speed = 0
-- function Car:faster(increase)
--   self.speed = self.speed + increase
--   return self.speed
-- end
--
-- local ferrari = Car.new{ name = "Ferrari" }
-- local lamborghini = Car.new{ name = "Lamborghini", speed = 50 }
-- local cars = { ferrari, lamborghini }
--
-- assert(ferrari.speed == 0)
-- assert(lamborghini.speed == 50)
-- tablex.map_named_method("faster", cars, 10)
-- assert(ferrari.speed == 10)
-- assert(lamborghini.speed == 60)
function tablex.map_named_method (name,t,...)
    utils.assert_string(1,name)
    assert_arg_indexable(2,t)
    local res = {}
    for i = 1,#t do
        local val = t[i]
        local fun = val[name]
        res[i] = fun(val,...)
    end
    return setmeta(res,t,'List')
end

--- apply a function to all values of a table, in-place.
-- Any extra arguments are passed to the function.
-- @func fun A function that takes at least one argument
-- @tab t a table
-- @param ... extra arguments passed to `fun`
-- @see tablex.foreach
function tablex.transform (fun,t,...)
    assert_arg_iterable(1,t)
    fun = function_arg(1,fun)
    for k,v in pairs(t) do
        t[k] = fun(v,...)
    end
end

--- generate a table of all numbers in a range.
-- This is consistent with a numerical for loop.
-- @int start  number
-- @int finish number
-- @int[opt=1] step  make this negative for start < finish
function tablex.range (start,finish,step)
    local res
    step = step or 1
    if start == finish then
        res = {start}
    elseif (start > finish and step > 0) or (finish > start and step < 0) then
        res = {}
    else
        local k = 1
        res = {}
        for i=start,finish,step do res[k]=i; k=k+1 end
    end
    return makelist(res)
end

--- apply a function to values from two tables.
-- @within MappingAndFiltering
-- @func fun a function of at least two arguments
-- @tab t1 a table
-- @tab t2 a table
-- @param ... extra arguments
-- @return a table
-- @usage map2('+',{1,2,3,m=4},{10,20,30,m=40}) is {11,22,23,m=44}
function tablex.map2 (fun,t1,t2,...)
    assert_arg_iterable(1,t1)
    assert_arg_iterable(2,t2)
    fun = function_arg(1,fun)
    local res = {}
    for k,v in pairs(t1) do
        res[k] = fun(v,t2[k],...)
    end
    return setmeta(res,t1,'List')
end

--- apply a function to values from two arrays.
-- The result will be the length of the shortest array.
-- @within MappingAndFiltering
-- @func fun a function of at least two arguments
-- @array t1 a list-like table
-- @array t2 a list-like table
-- @param ... extra arguments
-- @usage imap2('+',{1,2,3,m=4},{10,20,30,m=40}) is {11,22,23}
function tablex.imap2 (fun,t1,t2,...)
    assert_arg_indexable(2,t1)
    assert_arg_indexable(3,t2)
    fun = function_arg(1,fun)
    local res,n = {},math.min(#t1,#t2)
    for i = 1,n do
        res[i] = fun(t1[i],t2[i],...)
    end
    return res
end

--- 'reduce' a list using a binary function.
-- @func fun a function of two arguments
-- @array t a list-like table
-- @array memo optional initial memo value. Defaults to first value in table.
-- @return the result of the function
-- @usage reduce('+',{1,2,3,4}) == 10
function tablex.reduce (fun,t,memo)
    assert_arg_indexable(2,t)
    fun = function_arg(1,fun)
    local n = #t
    if n == 0 then
        return memo
    end
    local res = memo and fun(memo, t[1]) or t[1]
    for i = 2,n do
        res = fun(res,t[i])
    end
    return res
end

--- apply a function to all elements of a table.
-- The arguments to the function will be the value,
-- the key and _finally_ any extra arguments passed to this function.
-- Note that the Lua 5.0 function table.foreach passed the _key_ first.
-- @within Iterating
-- @tab t a table
-- @func fun a function on the elements; `function(value, key, ...)`
-- @param ... extra arguments passed to `fun`
-- @see tablex.transform
function tablex.foreach(t,fun,...)
    assert_arg_iterable(1,t)
    fun = function_arg(2,fun)
    for k,v in pairs(t) do
        fun(v,k,...)
    end
end

--- apply a function to all elements of a list-like table in order.
-- The arguments to the function will be the value,
-- the index and _finally_ any extra arguments passed to this function
-- @within Iterating
-- @array t a table
-- @func fun a function with at least one argument
-- @param ... optional arguments
function tablex.foreachi(t,fun,...)
    assert_arg_indexable(1,t)
    fun = function_arg(2,fun)
    for i = 1,#t do
        fun(t[i],i,...)
    end
end

--- Apply a function to a number of tables.
-- A more general version of map
-- The result is a table containing the result of applying that function to the
-- ith value of each table. Length of output list is the minimum length of all the lists
-- @within MappingAndFiltering
-- @func fun a function of n arguments
-- @tab ... n tables
-- @usage mapn(function(x,y,z) return x+y+z end, {1,2,3},{10,20,30},{100,200,300}) is {111,222,333}
-- @usage mapn(math.max, {1,20,300},{10,2,3},{100,200,100}) is    {100,200,300}
-- @param fun A function that takes as many arguments as there are tables
function tablex.mapn(fun,...)
    fun = function_arg(1,fun)
    local res = {}
    local lists = {...}
    local minn = 1e40
    for i = 1,#lists do
        minn = min(minn,#(lists[i]))
    end
    for i = 1,minn do
        local args,k = {},1
        for j = 1,#lists do
            args[k] = lists[j][i]
            k = k + 1
        end
        res[#res+1] = fun(unpack(args))
    end
    return res
end

--- call the function with the key and value pairs from a table.
-- The function can return a value and a key (note the order!). If both
-- are not nil, then this pair is inserted into the result: if the key already exists, we convert the value for that
-- key into a table and append into it. If only value is not nil, then it is appended to the result.
-- @within MappingAndFiltering
-- @func fun A function which will be passed each key and value as arguments, plus any extra arguments to pairmap.
-- @tab t A table
-- @param ... optional arguments
-- @usage pairmap(function(k,v) return v end,{fred=10,bonzo=20}) is {10,20} _or_ {20,10}
-- @usage pairmap(function(k,v) return {k,v},k end,{one=1,two=2}) is {one={'one',1},two={'two',2}}
function tablex.pairmap(fun,t,...)
    assert_arg_iterable(1,t)
    fun = function_arg(1,fun)
    local res = {}
    for k,v in pairs(t) do
        local rv,rk = fun(k,v,...)
        if rk then
            if res[rk] then
                if type(res[rk]) == 'table' then
                    table.insert(res[rk],rv)
                else
                    res[rk] = {res[rk], rv}
                end
            else
                res[rk] = rv
            end
        else
            res[#res+1] = rv
        end
    end
    return res
end

local function keys_op(i,v) return i end

--- return all the keys of a table in arbitrary order.
-- @within Extraction
-- @tab t A list-like table where the values are the keys of the input table
function tablex.keys(t)
    assert_arg_iterable(1,t)
    return makelist(tablex.pairmap(keys_op,t))
end

local function values_op(i,v) return v end

--- return all the values of the table in arbitrary order
-- @within Extraction
-- @tab t A list-like table where the values are the values of the input table
function tablex.values(t)
    assert_arg_iterable(1,t)
    return makelist(tablex.pairmap(values_op,t))
end

local function index_map_op (i,v) return i,v end

--- create an index map from a list-like table. The original values become keys,
-- and the associated values are the indices into the original list.
-- @array t a list-like table
-- @return a map-like table
function tablex.index_map (t)
    assert_arg_indexable(1,t)
    return makemap(tablex.pairmap(index_map_op,t))
end

local function set_op(i,v) return true,v end

--- create a set from a list-like table. A set is a table where the original values
-- become keys, and the associated values are all true.
-- @array t a list-like table
-- @return a set (a map-like table)
function tablex.makeset (t)
    assert_arg_indexable(1,t)
    return setmetatable(tablex.pairmap(set_op,t),require('pl.Set'))
end

--- combine two tables, either as union or intersection. Corresponds to
-- set operations for sets () but more general. Not particularly
-- useful for list-like tables.
-- @within Merging
-- @tab t1 a table
-- @tab t2 a table
-- @bool dup true for a union, false for an intersection.
-- @usage merge({alice=23,fred=34},{bob=25,fred=34}) is {fred=34}
-- @usage merge({alice=23,fred=34},{bob=25,fred=34},true) is {bob=25,fred=34,alice=23}
-- @see tablex.index_map
function tablex.merge (t1,t2,dup)
    assert_arg_iterable(1,t1)
    assert_arg_iterable(2,t2)
    local res = {}
    for k,v in pairs(t1) do
        if dup or t2[k] then res[k] = v end
    end
    if dup then
      for k,v in pairs(t2) do
        res[k] = v
      end
    end
    return setmeta(res,t1,'Map')
end

--- the union of two map-like tables.
-- If there are duplicate keys, the second table wins.
-- @tab t1 a table
-- @tab t2 a table
-- @treturn tab
-- @see tablex.merge
function tablex.union(t1, t2)
    return tablex.merge(t1, t2, true)
end

--- the intersection of two map-like tables.
-- @tab t1 a table
-- @tab t2 a table
-- @treturn tab
-- @see tablex.merge
function tablex.intersection(t1, t2)
    return tablex.merge(t1, t2, false)
end

--- a new table which is the difference of two tables.
-- With sets (where the values are all true) this is set difference and
-- symmetric difference depending on the third parameter.
-- @within Merging
-- @tab s1 a map-like table or set
-- @tab s2 a map-like table or set
-- @bool symm symmetric difference (default false)
-- @return a map-like table or set
function tablex.difference (s1,s2,symm)
    assert_arg_iterable(1,s1)
    assert_arg_iterable(2,s2)
    local res = {}
    for k,v in pairs(s1) do
        if s2[k] == nil then res[k] = v end
    end
    if symm then
        for k,v in pairs(s2) do
            if s1[k] == nil then res[k] = v end
        end
    end
    return setmeta(res,s1,'Map')
end

--- A table where the key/values are the values and value counts of the table.
-- @array t a list-like table
-- @func cmp a function that defines equality (otherwise uses ==)
-- @return a map-like table
-- @see seq.count_map
function tablex.count_map (t,cmp)
    assert_arg_indexable(1,t)
    local res,mask = {},{}
    cmp = function_arg(2,cmp or '==')
    local n = #t
    for i = 1,#t do
        local v = t[i]
        if not mask[v] then
            mask[v] = true
            -- check this value against all other values
            res[v] = 1  -- there's at least one instance
            for j = i+1,n do
                local w = t[j]
                local ok = cmp(v,w)
                if ok then
                    res[v] = res[v] + 1
                    mask[w] = true
                end
            end
        end
    end
    return makemap(res)
end

--- filter an array's values using a predicate function
-- @within MappingAndFiltering
-- @array t a list-like table
-- @func pred a boolean function
-- @param arg optional argument to be passed as second argument of the predicate
function tablex.filter (t,pred,arg)
    assert_arg_indexable(1,t)
    pred = function_arg(2,pred)
    local res,k = {},1
    for i = 1,#t do
        local v = t[i]
        if pred(v,arg) then
            res[k] = v
            k = k + 1
        end
    end
    return setmeta(res,t,'List')
end

--- return a table where each element is a table of the ith values of an arbitrary
-- number of tables. It is equivalent to a matrix transpose.
-- @within Merging
-- @usage zip({10,20,30},{100,200,300}) is {{10,100},{20,200},{30,300}}
-- @array ... arrays to be zipped
function tablex.zip(...)
    return tablex.mapn(function(...) return {...} end,...)
end

local _copy
function _copy (dest,src,idest,isrc,nsrc,clean_tail)
    idest = idest or 1
    isrc = isrc or 1
    local iend
    if not nsrc then
        nsrc = #src
        iend = #src
    else
        iend = isrc + min(nsrc-1,#src-isrc)
    end
    if dest == src then -- special case
        if idest > isrc and iend >= idest then -- overlapping ranges
            src = tablex.sub(src,isrc,nsrc)
            isrc = 1; iend = #src
        end
    end
    for i = isrc,iend do
        dest[idest] = src[i]
        idest = idest + 1
    end
    if clean_tail then
        tablex.clear(dest,idest)
    end
    return dest
end

--- copy an array into another one, clearing `dest` after `idest+nsrc`, if necessary.
-- @within Copying
-- @array dest a list-like table
-- @array src a list-like table
-- @int[opt=1] idest where to start copying values into destination
-- @int[opt=1] isrc where to start copying values from source
-- @int[opt=#src] nsrc number of elements to copy from source
function tablex.icopy (dest,src,idest,isrc,nsrc)
    assert_arg_indexable(1,dest)
    assert_arg_indexable(2,src)
    return _copy(dest,src,idest,isrc,nsrc,true)
end

--- copy an array into another one.
-- @within Copying
-- @array dest a list-like table
-- @array src a list-like table
-- @int[opt=1] idest where to start copying values into destination
-- @int[opt=1] isrc where to start copying values from source
-- @int[opt=#src] nsrc number of elements to copy from source
function tablex.move (dest,src,idest,isrc,nsrc)
    assert_arg_indexable(1,dest)
    assert_arg_indexable(2,src)
    return _copy(dest,src,idest,isrc,nsrc,false)
end

function tablex._normalize_slice(self,first,last)
  local sz = #self
  if not first then first=1 end
  if first<0 then first=sz+first+1 end
  -- make the range _inclusive_!
  if not last then last=sz end
  if last < 0 then last=sz+1+last end
  return first,last
end

--- Extract a range from a table, like  'string.sub'.
-- If first or last are negative then they are relative to the end of the list
-- eg. sub(t,-2) gives last 2 entries in a list, and
-- sub(t,-4,-2) gives from -4th to -2nd
-- @within Extraction
-- @array t a list-like table
-- @int first An index
-- @int last An index
-- @return a new List
function tablex.sub(t,first,last)
    assert_arg_indexable(1,t)
    first,last = tablex._normalize_slice(t,first,last)
    local res={}
    for i=first,last do append(res,t[i]) end
    return setmeta(res,t,'List')
end

--- set an array range to a value. If it's a function we use the result
-- of applying it to the indices.
-- @array t a list-like table
-- @param val a value
-- @int[opt=1] i1 start range
-- @int[opt=#t] i2 end range
function tablex.set (t,val,i1,i2)
    assert_arg_indexable(1,t)
    i1,i2 = i1 or 1,i2 or #t
    if types.is_callable(val) then
        for i = i1,i2 do
            t[i] = val(i)
        end
    else
        for i = i1,i2 do
            t[i] = val
        end
    end
end

--- create a new array of specified size with initial value.
-- @int n size
-- @param val initial value (can be `nil`, but don't expect `#` to work!)
-- @return the table
function tablex.new (n,val)
    local res = {}
    tablex.set(res,val,1,n)
    return res
end

--- clear out the contents of a table.
-- @array t a list
-- @param istart optional start position
function tablex.clear(t,istart)
    istart = istart or 1
    for i = istart,#t do remove(t) end
end

--- insert values into a table.
-- similar to `table.insert` but inserts values from given table `values`,
-- not the object itself, into table `t` at position `pos`.
-- @within Copying
-- @array t the list
-- @int[opt] position (default is at end)
-- @array values
function tablex.insertvalues(t, ...)
    assert_arg(1,t,'table')
    local pos, values
    if select('#', ...) == 1 then
        pos,values = #t+1, ...
    else
        pos,values = ...
    end
    if #values > 0 then
        for i=#t,pos,-1 do
            t[i+#values] = t[i]
        end
        local offset = 1 - pos
        for i=pos,pos+#values-1 do
            t[i] = values[i + offset]
        end
    end
    return t
end

--- remove a range of values from a table.
-- End of range may be negative.
-- @array t a list-like table
-- @int i1 start index
-- @int i2 end index
-- @return the table
function tablex.removevalues (t,i1,i2)
    assert_arg(1,t,'table')
    i1,i2 = tablex._normalize_slice(t,i1,i2)
    for i = i1,i2 do
        remove(t,i1)
    end
    return t
end

local _find
_find = function (t,value,tables)
    for k,v in pairs(t) do
        if v == value then return k end
    end
    for k,v in pairs(t) do
        if not tables[v] and type(v) == 'table' then
            tables[v] = true
            local res = _find(v,value,tables)
            if res then
                res = tostring(res)
                if type(k) ~= 'string' then
                    return '['..k..']'..res
                else
                    return k..'.'..res
                end
            end
        end
    end
end

--- find a value in a table by recursive search.
-- @within Finding
-- @tab t the table
-- @param value the value
-- @array[opt] exclude any tables to avoid searching
-- @return a fieldspec, e.g. 'a.b' or 'math.sin'
-- @usage search(_G,math.sin,{package.path}) == 'math.sin'
function tablex.search (t,value,exclude)
    assert_arg_iterable(1,t)
    local tables = {[t]=true}
    if exclude then
        for _,v in pairs(exclude) do tables[v] = true end
    end
    return _find(t,value,tables)
end

--- return an iterator to a table sorted by its keys
-- @within Iterating
-- @tab t the table
-- @func f an optional comparison function (f(x,y) is true if x < y)
-- @usage for k,v in tablex.sort(t) do print(k,v) end
-- @return an iterator to traverse elements sorted by the keys
function tablex.sort(t,f)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    tsort(keys,f)
    local i = 0
    return function()
        i = i + 1
        return keys[i], t[keys[i]]
    end
end

--- return an iterator to a table sorted by its values
-- @within Iterating
-- @tab t the table
-- @func f an optional comparison function (f(x,y) is true if x < y)
-- @usage for k,v in tablex.sortv(t) do print(k,v) end
-- @return an iterator to traverse elements sorted by the values
function tablex.sortv(t,f)
    f = function_arg(2, f or '<')
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    tsort(keys,function(x, y) return f(t[x], t[y]) end)
    local i = 0
    return function()
        i = i + 1
        return keys[i], t[keys[i]]
    end
end

--- modifies a table to be read only.
-- This only offers weak protection. Tables can still be modified with
-- `table.insert` and `rawset`.
--
-- *NOTE*: for Lua 5.1 length, pairs and ipairs will not work, since the
-- equivalent metamethods are only available in Lua 5.2 and newer.
-- @tab t the table
-- @return the table read only (a proxy).
function tablex.readonly(t)
    local mt = {
        __index=t,
        __newindex=function(t, k, v) error("Attempt to modify read-only table", 2) end,
        __pairs=function() return pairs(t) end,
        __ipairs=function() return ipairs(t) end,
        __len=function() return #t end,
        __metatable=false
    }
    return setmetatable({}, mt)
end

return tablex

end)(require)

-- short names for the app
V.stringx = V['pl.stringx']
V.tablex = V['pl.tablex']
V.utils = V['pl.utils']

V.Caelum = (function()
-- The main table for the Caelum library..
local Caelum = {}

Caelum._validation_levels = {
    none = 0,
    strict = 3
}
Caelum._current_validation_level = Caelum._validation_levels.strict

-- A cache for array metatables. This helps to avoid recreating metatables for the same
-- array type, improving performance. The metatables are weakly referenced ('v' mode),
-- allowing them to be garbage collected if they are no longer in use.
local array_metatable_cache = setmetatable({}, { __mode = "v" })

--@param constructor (function|table) The constructor to use.
--@param init_val (*) The initial value or table of values to pass to the constructor.
--@param expected_type_name (string) [Optional] The name of the type being constructed, used for error messages.
--@return (*) The newly constructed object.
--@error If the constructor fails or is of an invalid type.
local function safe_construct(constructor, init_val, expected_type_name)
    -- If no constructor is provided, just return the initial value.
    if constructor == nil then
        return init_val
    end
    
    if type(constructor) == "function" then
        local success, result = pcall(constructor, init_val)
        if success then
            return result
        else
            error(string.format("Failed to construct %s: %s", expected_type_name or "object", result))
        end
    end
    
    if type(constructor) == "table" and constructor.new then
        local success, result = pcall(constructor.new, constructor, init_val or {})
        if success then
            return result
        else
            error(string.format("Failed to construct %s via .new(): %s", expected_type_name or "object", result))
        end
    end
    
    local mt = getmetatable(constructor)
    if mt and mt.__call then
        local success, result = pcall(constructor,  init_val)
        if success then
            return result
        else
            error(string.format("Failed to construct %s via __call: %s", expected_type_name or "object", result))
        end
    end
    
    error(string.format("Invalid constructor for %s: expected function or table with .new method", expected_type_name or "object"))
end


--[[
Creates a deep copy of an object, typically a table.
It recursively copies all keys and values, including metatables.
It also handles cyclic references to prevent infinite loops.

@param obj (*) The object to copy.
@param seen (table) [Internal] A table used to track already copied objects to handle cycles.
@return (*) A deep copy of the object.
]]
local function deep_copy(obj, seen)
    seen = seen or {}
    
    if type(obj) ~= "table" then
        return obj
    end

    if seen[obj] then
        return seen[obj]
    end

    if next(obj) == nil then
        return {}
    end
    
    local copy = {}
    seen[obj] = copy
    
    local mt = getmetatable(obj)
    if mt then
        setmetatable(copy, mt)
    end
    
    for k, v in pairs(obj) do
        copy[deep_copy(k, seen)] = deep_copy(v, seen)
    end
    
    return copy
end

--[[
Validates and potentially converts a single element for a Caelum array.
This function is the core of type safety for arrays. It checks if an element
matches the expected primitive type or complex type (struct/class). If it's a
plain table meant to be a struct, it attempts to construct the struct instance.

@param element (*) The element to validate.
@param element_type_info (table|function) The constructor or type information for the element.
@param element_type_name (string) The expected type name (e.g., "int", "MyStruct").
@param index (number) The index of the element in the array, for error reporting.
@return (*) The validated and possibly converted element.
@error If validation or conversion fails.
]]
local function validate_and_convert_element(element, element_type_info, element_type_name, index)
    -- Validation can be globally disabled for performance.
    if not Caelum._validation_enabled then
        return element
    end

    local element_type = type(element)
    local errors = {}

    if element_type_name == "int" then
        if element_type ~= "number" or element ~= math.floor(element) then
            table.insert(errors, string.format("expected int, got %s", element_type))
        end
    elseif element_type_name == "float" then
        if element_type ~= "number" then
            table.insert(errors, string.format("expected float, got %s", element_type))
        end
    elseif element_type_name == "string" then
        if element_type ~= "string" then
            table.insert(errors, string.format("expected string, got %s", element_type))
        end
    elseif element_type_name == "bool" then
        if element_type ~= "boolean" then
            table.insert(errors, string.format("expected boolean, got %s", element_type))
        end
    else
        if element_type == "table" then
            local element_mt = getmetatable(element)
            local element_class_table = element_mt and rawget(element_mt, "__class_table__")

            if element_class_table then
                local actual_type_name = element_class_table.__name
                if actual_type_name ~= element_type_name then
                    table.insert(errors, string.format("expected %s, got %s", element_type_name, actual_type_name))
                end
            else
                if element_type_info then
                    local success, converted = pcall(function()
                        return safe_construct(element_type_info, element, element_type_name)
                    end)
                    element = converted

                    local converted_mt = getmetatable(converted)
                    local converted_class_table = converted_mt and rawget(converted_mt, "__class_table__")
                    if converted_class_table then
                        local converted_type_name = converted_class_table.__name
                        if converted_type_name ~= element_type_name then
                            table.insert(errors, string.format("conversion failed: expected %s, got %s", element_type_name, converted_type_name))
                        end
                    end
                else
                    table.insert(errors, string.format("expected %s, got plain table", element_type_name))
                end
            end
        else
            table.insert(errors, string.format("expected %s, got %s", element_type_name, element_type))
        end
    end

    if #errors > 0 then
        local error_msg = string.format("Array element validation failed at index %d: %s", index, table.concat(errors, "; "))
        error(error_msg)
    end

    return element
end

--[[
Validates all existing elements in an array proxy.
This is typically called when an array is first created from a plain table,
to ensure all initial elements conform to the specified type.

@param proxy (table) The array proxy table.
]]
local function validate_existing_elements(proxy)
    if not Caelum._validation_enabled then
        return
    end

    local raw_array = rawget(proxy, "__array_data__")
    local element_type_info = rawget(proxy, "__element_type_info__")
    local element_type_name = rawget(proxy, "__element_type_name__")

    for i = 1, #raw_array do
        local element = raw_array[i]
        if element ~= nil then
            local validated_element = validate_and_convert_element(element, element_type_info, element_type_name, i)
            raw_array[i] = validated_element
        end
    end
end

--[[
Set the value of the element of an array at that index position.
@param proxy (table) The array proxy.
@param index (number) The index to set.
@param value (*) The new value for the element.
@error If element validation, or array-level validation fails.
]]
local function array_set_element(proxy, index, value)

    if not Caelum._validation_enabled then
        rawget(proxy, "__array_data__")[index] = value
        return
    end

    local raw_array = rawget(proxy, "__array_data__")
    local element_type_info = rawget(proxy, "__element_type_info__")
    local element_type_name = rawget(proxy, "__element_type_name__")
    local field_meta = rawget(proxy, "__field_meta__")
    local parent_instance = rawget(proxy, "__parent_instance__")
    local parent_field_name = rawget(proxy, "__parent_field_name__")

    if not raw_array then
        error("Array data not initialized")
    end

    local validated_element = validate_and_convert_element(value, element_type_info, element_type_name, index)
    
    local old_value = raw_array[index]
    raw_array[index] = validated_element

    if field_meta and field_meta.validate_fn and Caelum._validation_enabled then
        local pcall_returns = { pcall(field_meta.validate_fn, proxy, parent_instance) }
        local pcall_ok = pcall_returns[1]
        local validation_success = pcall_returns[2]
        local error_message = pcall_returns[3]

        if not pcall_ok then
            raw_array[index] = old_value
            error("Array validator script error: " .. tostring(validation_success))
        elseif not validation_success then
            raw_array[index] = old_value
            error(string.format("Array validation failed: %s", error_message or "invalid state"))
        end
    end

    if parent_instance and parent_field_name then
        local parent_mt = getmetatable(parent_instance)
        local parent_class_table = parent_mt and rawget(parent_mt, "__class_table__")
        if parent_class_table then
            local on_field_changed = rawget(parent_class_table, "__on_field_changed__")
            if on_field_changed and type(on_field_changed) == "function" then
                on_field_changed(parent_instance, parent_field_name, proxy)
            end
        end
    end
end

local array_push, array_pop, array_insert, array_remove, array_clear
local array_find, array_forEach, array_map, array_filter, validate_array_completely

local array_handlers = {
    push    = function(self, value) return array_push(self, value) end,
    pop     = function(self) return array_pop(self) end,
    insert  = function(self, index, value) return array_insert(self, index, value) end,
    remove  = function(self, index) return array_remove(self, index) end,
    clear   = function(self) return array_clear(self) end,
    find    = function(self, predicate) return array_find(self, predicate) end,
    forEach = function(self, callback) return array_forEach(self, callback) end,
    map     = function(self, callback) return array_map(self, callback) end,
    filter  = function(self, predicate) return array_filter(self, predicate) end,
    validate = function(self) return validate_array_completely(self) end,
}

--[[
Creates and caches the metatable for a Caelum array proxy.
@param element_type_info (table|function) The constructor or type info for elements.
@param element_type_name (string) The name of the element type.
@param field_meta (table) Metadata about the field this array belongs to.
@return (table) The array metatable.
]]
local function create_array_metatable(element_type_info, element_type_name, field_meta)
    return {
        __index = function(proxy, key)
            if key == "length" or key == "size" then
                return #rawget(proxy, "__array_data__")
            elseif array_handlers[key] then
                return array_handlers[key]
            elseif type(key) == "number" and key > 0 and key == math.floor(key) then
                local raw_array = rawget(proxy, "__array_data__")
                return raw_array[key]
            else
                return rawget(proxy, key)
            end
        end,

        __newindex = function(proxy, key, value)
            if type(key) == "number" and key > 0 and key == math.floor(key) then
                array_set_element(proxy, key, value)
            else
                if type(key) == "string" and key:match("^__.*__$") then
                    error("Cannot modify array metadata: " .. key)
                end
                rawset(proxy, key, value)
            end
        end,

        __len = function(proxy)
            local raw_array = rawget(proxy, "__array_data__")
            return #raw_array
        end,

        __pairs = function(proxy)
            local raw_array = rawget(proxy, "__array_data__")
            return pairs(raw_array)
        end,
        __ipairs = function(proxy)
            local raw_array = rawget(proxy, "__array_data__")
            return ipairs(raw_array)
        end,

        __tostring = function(proxy)
            local raw_array = rawget(proxy, "__array_data__")
            local element_type_name = rawget(proxy, "__element_type_name__")
            local elements = {}
            for i = 1, #raw_array do
                local elem_str = tostring(raw_array[i])
                table.insert(elements, elem_str)
            end
            return string.format("[%s]<%s>", table.concat(elements, ", "), element_type_name)
        end,

        __eq = function(proxy_a, proxy_b)
            if type(proxy_b) ~= "table" or not rawget(proxy_b, "__array_data__") then return false end
            local raw_a = rawget(proxy_a, "__array_data__")
            local raw_b = rawget(proxy_b, "__array_data__")
            if #raw_a ~= #raw_b then return false end

            for i = 1, #raw_a do
                if raw_a[i] ~= raw_b[i] then return false end
            end
            return true
        end,

        __concat = function(proxy_a, proxy_b)
            local raw_a = rawget(proxy_a, "__array_data__")
            local element_type_info = rawget(proxy_a, "__element_type_info__")
            local element_type_name = rawget(proxy_a, "__element_type_name__")
            local field_meta = rawget(proxy_a, "__field_meta__")

            local result = {}

            for i = 1, #raw_a do
                table.insert(result, raw_a[i])
            end

            local raw_b = type(proxy_b) == "table" and (rawget(proxy_b, "__array_data__") or proxy_b) or {proxy_b}
            
            for i = 1, #raw_b do
                local validated_element = validate_and_convert_element(raw_b[i], element_type_info, element_type_name, #result + 1)
                table.insert(result, validated_element)
            end

            return create_array_proxy(result, element_type_info, element_type_name, field_meta)
        end
    }
end

--[[
Creates a proxy table that wraps a raw Lua table to behave like a typed array.
It sets up the metatable and all necessary internal data for validation and functionality.

@param raw_array (table) The initial table of elements. Can be empty.
@param element_type_info (table|function) The constructor or type info for elements.
@param element_type_name (string) The name of the element type.
@param field_meta (table) Metadata about the class field this array belongs to.
@param parent_instance (table) The instance that holds this array.
@param field_name (string) The name of the field on the parent instance.
@return (table) The newly created array proxy.
]]
local function create_array_proxy(raw_array, element_type_info, element_type_name, field_meta, parent_instance, field_name)
    if type(raw_array) ~= "table" then
        raw_array = {}
    end

    --local cache_key = element_type_name .. (field_meta and field_meta.__field_name_for_validation or "")
    local cache_key = element_type_name

    local array_mt = array_metatable_cache[cache_key]
    if not array_mt then
        array_mt = create_array_metatable(element_type_info, element_type_name, field_meta)
        array_metatable_cache[cache_key] = array_mt
    end
    local proxy = {
        __array_data__ = raw_array,
        __element_type_info__ = element_type_info,
        __element_type_name__ = element_type_name,
        __field_meta__ = field_meta,
        __parent_instance__ = parent_instance, 
        __parent_field_name__ = field_name
    }

    setmetatable(proxy, array_mt)

    -- If validation is enabled, check all the initial elements provided in `raw_array`.
    if Caelum._validation_enabled then
        validate_existing_elements(proxy)
    end

    return proxy
end

--[[
Performs a complete and deep validation of the array.

@param proxy (table) The array proxy to validate.
@return (boolean) `true` if the entire array is valid, `false` otherwise.
@return (table) A list of error messages if validation fails.
]]
function validate_array_completely(proxy)
    if not Caelum._validation_enabled then
        return
    end
    
    local raw_array = rawget(proxy, "__array_data__")
    local element_type_info = rawget(proxy, "__element_type_info__")
    local element_type_name = rawget(proxy, "__element_type_name__")
    local field_meta = rawget(proxy, "__field_meta__")
    local parent_instance = rawget(proxy, "__parent_instance__")
    local parent_field_name = rawget(proxy, "__parent_field_name__")
    local all_errors = {}

    for i = 1, #raw_array do
        local element = raw_array[i]
        if element ~= nil then
            local success, errors = pcall(validate_and_convert_element, element, element_type_info, element_type_name, i)
            if not success then
                table.insert(all_errors, string.format("Element %d: %s", i, errors))
            else
                if type(element) == "table" then
                    local element_mt = getmetatable(element)
                    local element_class_table = element_mt and rawget(element_mt, "__class_table__")
                    if element_class_table then
                        local element_validation_success, element_validation_errors = pcall(Caelum.validate_instance, element)
                        if not element_validation_success then
                            table.insert(all_errors, string.format("Element %d internal validation: %s", i, table.concat(element_validation_errors, "; ")))
                        end
                    end
                end
            end
        end
    end

    if field_meta and parent_instance and parent_field_name then
        local valid, errors = Caelum.validate_field(parent_instance, parent_field_name, raw_array, field_meta)
        if not valid then
            for _, err in ipairs(errors) do
                table.insert(all_errors, err)
            end
        end
    end

    return #all_errors == 0, all_errors
end

--[[ Implementation of the `push` method for Caelum arrays. ]]
array_push = function(proxy, value)
    local raw_array = rawget(proxy, "__array_data__")
    local index = #raw_array + 1
    -- Use array_set_element to ensure the new value is validated.
    array_set_element(proxy, index, value)
    return proxy -- Allow chaining.
end

--[[ Implementation of the `pop` method. ]]
array_pop = function(proxy)
    local raw_array = rawget(proxy, "__array_data__")
    if #raw_array == 0 then return nil end

    local value = table.remove(raw_array)
    
    local field_meta = rawget(proxy, "__field_meta__")
    local parent_instance = rawget(proxy, "__parent_instance__")
    local parent_field_name = rawget(proxy, "__parent_field_name__")
    if field_meta and field_meta.validate_fn and Caelum._validation_enabled then
        local valid, errors = Caelum.validate_field(parent_instance, parent_field_name, proxy, field_meta)
        if not valid then
            error(string.format("Array validation failed after pop for field '%s': %s", parent_field_name, table.concat(errors, "; ")))
        end
    end

    if parent_instance and parent_field_name then
        local parent_mt = getmetatable(parent_instance)
        local parent_class_table = parent_mt and rawget(parent_mt, "__class_table__")
        if parent_class_table then
            local on_field_changed = rawget(parent_class_table, "__on_field_changed__")
            if on_field_changed and type(on_field_changed) == "function" then
                on_field_changed(parent_instance, parent_field_name, proxy)
            end
        end
    end
    
    return value
end

--[[ Implementation of the `insert` method. ]]
array_insert = function(proxy, index, value)
    local raw_array = rawget(proxy, "__array_data__")
    if index < 1 or index > #raw_array + 1 then
        error(string.format("Invalid index %d for insert (array size %d)", index, #raw_array))
    end

    table.insert(raw_array, index, nil) 
    array_set_element(proxy, index, value) 
    
    return proxy
end

--[[ Implementation of the `remove` method. ]]
array_remove = function(proxy, index)
    local raw_array = rawget(proxy, "__array_data__")
    if index < 1 or index > #raw_array then
        error(string.format("Invalid index %d for remove (array size %d)", index, #raw_array))
    end
    local value = table.remove(raw_array, index)

    local field_meta = rawget(proxy, "__field_meta__")
    local parent_instance = rawget(proxy, "__parent_instance__")
    local parent_field_name = rawget(proxy, "__parent_field_name__")
    if field_meta and field_meta.validate_fn and Caelum._validation_enabled then
        local valid, errors = Caelum.validate_field(parent_instance, parent_field_name, proxy, field_meta)
        if not valid then
            error(string.format("Array validation failed after remove for field '%s': %s", parent_field_name, table.concat(errors, "; ")))
        end
    end
    if parent_instance and parent_field_name then
        local parent_mt = getmetatable(parent_instance)
        local parent_class_table = parent_mt and rawget(parent_mt, "__class_table__")
        if parent_class_table then
            local on_field_changed = rawget(parent_class_table, "__on_field_changed__")
            if on_field_changed and type(on_field_changed) == "function" then
                on_field_changed(parent_instance, parent_field_name, proxy)
            end
        end
    end
    
    return value
end

--[[ Implementation of the `clear` method. ]]
array_clear = function(proxy)
    local raw_array = rawget(proxy, "__array_data__")
    for i = #raw_array, 1, -1 do
        raw_array[i] = nil
    end

    local field_meta = rawget(proxy, "__field_meta__")
    local parent_instance = rawget(proxy, "__parent_instance__")
    local parent_field_name = rawget(proxy, "__parent_field_name__")
    if field_meta and field_meta.validate_fn and Caelum._validation_enabled then
        local valid, errors = Caelum.validate_field(parent_instance, parent_field_name, proxy, field_meta)
        if not valid then
            error(string.format("Array validation failed after clear for field '%s': %s", parent_field_name, table.concat(errors, "; ")))
        end
    end
    if parent_instance and parent_field_name then
        local parent_mt = getmetatable(parent_instance)
        local parent_class_table = parent_mt and rawget(parent_mt, "__class_table__")
        if parent_class_table then
            local on_field_changed = rawget(parent_class_table, "__on_field_changed__")
            if on_field_changed and type(on_field_changed) == "function" then
                on_field_changed(parent_instance, parent_field_name, proxy)
            end
        end
    end
end

--[[
Implementation of the `find` method.
Iterates the array and returns the first element for which the predicate function returns true.

@param proxy (table) The array proxy.
@param predicate (function) A function that takes `(element, index, array)` and returns boolean.
@return (*) The found element, or `nil`.
]]
array_find = function(proxy, predicate)
    local raw_array = rawget(proxy, "__array_data__")
    for i = 1, #raw_array do
        if predicate(raw_array[i], i, proxy) then
            return raw_array[i]
        end
    end
    return nil
end

--[[
Implementation of the `forEach` method.
Executes a callback function for each element in the array.

@param proxy (table) The array proxy.
@param callback (function) A function that takes `(element, index, array)`.
]]
array_forEach = function(proxy, callback)
    local raw_array = rawget(proxy, "__array_data__")
    for i = 1, #raw_array do
        callback(raw_array[i], i, proxy)
    end
end

--[[
Implementation of the `map` method.
Creates a new Caelum array containing the results of calling a callback function
on every element in the original array.

@param proxy (table) The array proxy.
@param callback (function) A function that takes `(element, index, array)` and returns a new value.
@return (table) A new Caelum array proxy.
]]
array_map = function(proxy, callback)
    local raw_array = rawget(proxy, "__array_data__")
    local new_array_data = {}
    local element_type_info = rawget(proxy, "__element_type_info__")
    local element_type_name = rawget(proxy, "__element_type_name__")
    local field_meta = rawget(proxy, "__field_meta__")

    for i = 1, #raw_array do
        local transformed_element = callback(raw_array[i], i, proxy)
        local validated_element = validate_and_convert_element(transformed_element, element_type_info, element_type_name, i)
        table.insert(new_array_data, validated_element)
    end
    return create_array_proxy(new_array_data, element_type_info, element_type_name, field_meta)
end

--[[
Implementation of the `filter` method.
Creates a new Caelum array with all elements that pass the test implemented
by the provided predicate function.

@param proxy (table) The array proxy.
@param predicate (function) A function that takes `(element, index, array)` and returns boolean.
@return (table) A new Caelum array proxy.
]]
array_filter = function(proxy, predicate)
    local raw_array = rawget(proxy, "__array_data__")
    local new_array_data = {}
    local element_type_info = rawget(proxy, "__element_type_info__")
    local element_type_name = rawget(proxy, "__element_type_name__")
    local field_meta = rawget(proxy, "__field_meta__")

    for i = 1, #raw_array do
        if predicate(raw_array[i], i, proxy) then
            table.insert(new_array_data, raw_array[i])
        end
    end
    return create_array_proxy(new_array_data, element_type_info, element_type_name, field_meta)
end

--[[
Public API function to get basic information about a Caelum array proxy.

@param array_proxy (table) The Caelum array.
@return (table|nil) A table with info (`length`, `element_type`, etc.), or `nil` if not a Caelum array.
]]
function Caelum.get_array_info(array_proxy)
    if type(array_proxy) ~= "table" then
        return nil
    end

    -- Check for the internal marker field.
    local raw_array = rawget(array_proxy, "__array_data__")
    if not raw_array then
        return nil
    end

    return {
        length = #raw_array,
        element_type = rawget(array_proxy, "__element_type_name__"),
        parent_field = rawget(array_proxy, "__parent_field_name__"),
        parent_instance = rawget(array_proxy, "__parent_instance__")
    }
end

--------------------------------------------------------------------------------
-- MAP
--------------------------------------------------------------------------------
local map_set, map_get, map_remove, map_clear, map_has, map_keys, map_values, map_forEach, validate_map_completely
local create_map_proxy

--[[
Validates and converts a single key or value for a Caelum map.

@param item (*) The key or value to validate.
@param item_type_info (table|function) The constructor or type information for the item.
@param item_type_name (string) The expected type name (e.g., "int", "MyStruct").
@param item_role_name (string) The role of the item ("key" or "value") for error messages.
@return (*) The validated and possibly converted item.
@error If validation or conversion fails.
]]
local function validate_and_convert_single_item(item, item_type_info, item_type_name, item_role_name)
    if not Caelum._validation_enabled then
        return item
    end

    local item_type = type(item)
    local errors = {}
    
    local function format_error(expected, got)
        return string.format("for map %s: expected %s, got %s", item_role_name, expected, got)
    end

    if item_type_name == "int" then
        if item_type ~= "number" or item ~= math.floor(item) then table.insert(errors, format_error("int", item_type)) end
    elseif item_type_name == "float" then
        if item_type ~= "number" then table.insert(errors, format_error("float", item_type)) end
    elseif item_type_name == "string" then
        if item_type ~= "string" then table.insert(errors, format_error("string", item_type)) end
    elseif item_type_name == "bool" then
        if item_type ~= "boolean" then table.insert(errors, format_error("bool", item_type)) end
    else
        if item_type == "table" then
            local item_mt = getmetatable(item)
            local item_class_table = item_mt and rawget(item_mt, "__class_table__")

            if item_class_table then
                local actual_type_name = item_class_table.__name
                if actual_type_name ~= item_type_name then
                    table.insert(errors, format_error(item_type_name, actual_type_name))
                end
            else
                if item_type_info then
                    local success, converted = pcall(safe_construct, item_type_info, item, item_type_name)
                    if not success then
                        error(string.format("Failed to construct map %s: %s", item_role_name, tostring(converted)))
                    end
                    item = converted
                else
                    table.insert(errors, format_error(item_type_name, "plain table"))
                end
            end
        else
            table.insert(errors, format_error(item_type_name, item_type))
        end
    end

    if #errors > 0 then
        error(table.concat(errors, "; "))
    end
    
    return item
end

--[[
Validates and converts a key-value pair for a Caelum map.

@param key (*) The key to validate.
@param value (*) The value to validate.
@param ... (type info) Metadata for keys and values.
@param skip_value_validation (boolean) If true, only the key is validated.
@return validated_key, validated_value
]]
local function validate_and_convert_entry(key, value, key_type_name, key_type_info, value_type_name, value_type_info, skip_value_validation)
    local validated_key = validate_and_convert_single_item(key, key_type_info, key_type_name, "key")
    
    if skip_value_validation then
        return validated_key, nil
    end

    local validated_value = validate_and_convert_single_item(value, value_type_info, value_type_name, "value")
    
    return validated_key, validated_value
end

--[[
Validates all existing entries in a map proxy. This is called on creation.
It creates a new data table to handle cases where keys themselves are converted 
]]
local function validate_existing_entries(proxy)
    if not Caelum._validation_enabled then
        return
    end

    local raw_map = rawget(proxy, "__map_data__")
    local key_type_info = rawget(proxy, "__key_type_info__")
    local key_type_name = rawget(proxy, "__key_type_name__")
    local value_type_info = rawget(proxy, "__value_type_info__")
    local value_type_name = rawget(proxy, "__value_type_name__")
    
    local new_map_data = {}
    for key, value in pairs(raw_map) do
        local validated_key, validated_value = validate_and_convert_entry(key, value, key_type_name, key_type_info, value_type_name, value_type_info)
        new_map_data[validated_key] = validated_value
    end
    rawset(proxy, "__map_data__", new_map_data)
end

--[[ Core function for setting a key-value pair in a map, handling validation, rollback, and notifications. ]]
local function map_set_entry(proxy, key, value)

    local raw_map = rawget(proxy, "__map_data__")

    if not Caelum._validation_enabled then   
        if raw_map[key] == nil then
            rawset(proxy, "__map_size__", rawget(proxy, "__map_size__") + 1)
        end
        raw_map[key] = value
        return
    end
    local key_type_info = rawget(proxy, "__key_type_info__")
    local key_type_name = rawget(proxy, "__key_type_name__")
    local value_type_info = rawget(proxy, "__value_type_info__")
    local value_type_name = rawget(proxy, "__value_type_name__")
    local field_meta = rawget(proxy, "__field_meta__")
    local parent_instance = rawget(proxy, "__parent_instance__")
    local parent_field_name = rawget(proxy, "__parent_field_name__")

    if not raw_map then error("Map data not initialized") end

    local validated_key, validated_value = validate_and_convert_entry(key, value, key_type_name, key_type_info, value_type_name, value_type_info)
    
    local old_value_exists = raw_map[validated_key] ~= nil
    local old_value = raw_map[validated_key]
    raw_map[validated_key] = validated_value

    if not old_value_exists then
        rawset(proxy, "__map_size__", rawget(proxy, "__map_size__") + 1)
    end

    if field_meta and field_meta.validate_fn and Caelum._validation_enabled then
        local pcall_returns = { pcall(field_meta.validate_fn, proxy, parent_instance) }
        if not pcall_returns[1] then
            raw_map[validated_key] = old_value
            if not old_value_exists then rawset(proxy, "__map_size__", rawget(proxy, "__map_size__") - 1) end
            error("Map validator script error: " .. tostring(pcall_returns[2]))
        elseif not pcall_returns[2] then
            raw_map[validated_key] = old_value
            if not old_value_exists then rawset(proxy, "__map_size__", rawget(proxy, "__map_size__") - 1) end
            error(string.format("Map validation failed: %s", pcall_returns[3] or "invalid state"))
        end
    end
    
    if parent_instance and parent_field_name then
        local parent_mt = getmetatable(parent_instance)
        local parent_class_table = parent_mt and rawget(parent_mt, "__class_table__")
        if parent_class_table then
            local on_field_changed = rawget(parent_class_table, "__on_field_changed__")
            if on_field_changed and type(on_field_changed) == "function" then
                on_field_changed(parent_instance, parent_field_name, proxy)
            end
        end
    end
end

-- A table of standard methods for Caelum map proxies.
map_handlers = {
    set     = function(self, key, value) map_set_entry(self, key, value); return self end,
    get     = function(self, key) return self[key] end, 
    remove  = function(self, key) return map_remove(self, key) end,
    clear   = function(self) return map_clear(self) end,
    has     = function(self, key) return self[key] ~= nil end,
    keys    = function(self) return map_keys(self) end,
    values  = function(self) return map_values(self) end,
    forEach = function(self, callback) return map_forEach(self, callback) end,
    validate = function(self) return validate_map_completely(self) end,
}

--[[ Creates and caches the metatable for a Caelum map proxy. ]]
local function create_map_metatable(key_type_info, key_type_name, value_type_info, value_type_name, field_meta)
    return {
        __index = function(proxy, key)
            if map_handlers[key] then
                return map_handlers[key]
            else
                local validated_key, _ = validate_and_convert_entry(key, nil, key_type_name, key_type_info, value_type_name, value_type_info, true)
                return rawget(proxy, "__map_data__")[validated_key]
            end
        end,

        __newindex = function(proxy, key, value)
            if map_handlers[key] then error("Cannot overwrite map method: " .. key) end
            map_set_entry(proxy, key, value)
        end,

        __len = function(proxy)
            return rawget(proxy, "__map_size__")
        end,

        __pairs = function(proxy)
            return pairs(rawget(proxy, "__map_data__"))
        end,

        __tostring = function(proxy)
            local elements = {}
            for k, v in pairs(rawget(proxy, "__map_data__")) do
                table.insert(elements, tostring(k) .. ": " .. tostring(v))
            end
            return string.format("{%s}<%s, %s>", table.concat(elements, ", "), rawget(proxy, "__key_type_name__"), rawget(proxy, "__value_type_name__"))
        end,

        __eq = function(proxy_a, proxy_b)

            if type(proxy_b) ~= "table" or not rawget(proxy_b, "__map_data__") then return false end
            if rawget(proxy_a, "__map_size__") ~= rawget(proxy_b, "__map_size__") then return false end

            local raw_a = rawget(proxy_a, "__map_data__")
            local raw_b = rawget(proxy_b, "__map_data__")

            
            if #proxy_a ~= #proxy_b then return false end

            for k, v_a in pairs(raw_a) do
                if v_a ~= raw_b[k] then return false end
            end
            return true
        end,
    }
end

local map_metatable_cache = {}

--[[ Creates a proxy table that wraps a raw Lua table to behave like a typed map. ]]
function create_map_proxy(raw_map, key_type_info, key_type_name, value_type_info, value_type_name, field_meta, parent_instance, field_name)
    if type(raw_map) ~= "table" then raw_map = {} end

    local cache_key = key_type_name .. "," .. value_type_name .. (field_meta and field_meta.__field_name_for_validation or "")
    local map_mt = map_metatable_cache[cache_key]
    if not map_mt then
        map_mt = create_map_metatable(key_type_info, key_type_name, value_type_info, value_type_name, field_meta)
        map_metatable_cache[cache_key] = map_mt
    end

    local size = 0
    for _ in pairs(raw_map) do size = size + 1 end

    local proxy = {
        __map_data__ = raw_map,
        __map_size__ = size,
        __key_type_info__ = key_type_info,
        __key_type_name__ = key_type_name,
        __value_type_info__ = value_type_info,
        __value_type_name__ = value_type_name,
        __field_meta__ = field_meta,
        __parent_instance__ = parent_instance,
        __parent_field_name__ = field_name
    }
    setmetatable(proxy, map_mt)

    if Caelum._validation_enabled then
        validate_existing_entries(proxy)
    end

    return proxy
end

--[[ Performs a complete and deep validation of a map proxy. ]]
function validate_map_completely(proxy)

    if not Caelum._validation_enabled then
        return 
    end

    local all_errors = {}
    local success, err = pcall(validate_existing_entries, proxy)
    if not success then
        table.insert(all_errors, "Map contains invalid entries: " .. tostring(err))
    end
    return #all_errors == 0, all_errors
end

--[[ Implementation of map utility methods ]]
map_remove = function(proxy, key)
    local key_type_info = rawget(proxy, "__key_type_info__")
    local key_type_name = rawget(proxy, "__key_type_name__")
    local validated_key = validate_and_convert_single_item(key, key_type_info, key_type_name, "key")

    local raw_map = rawget(proxy, "__map_data__")
    local old_value = raw_map[validated_key]

    if old_value ~= nil then
        raw_map[validated_key] = nil
        rawset(proxy, "__map_size__", rawget(proxy, "__map_size__") - 1)
    end

    return old_value
end

map_clear = function(proxy)
    rawset(proxy, "__map_data__", {})
    rawset(proxy, "__map_size__", 0)
end

map_keys = function(proxy)
    local keys_array = {}
    for k, _ in pairs(rawget(proxy, "__map_data__")) do table.insert(keys_array, k) end
    return keys_array
end

map_values = function(proxy)
    local values_array = {}
    for _, v in pairs(rawget(proxy, "__map_data__")) do table.insert(values_array, v) end
    return values_array
end

map_forEach = function(proxy, callback)
    for k, v in pairs(rawget(proxy, "__map_data__")) do callback(v, k, proxy) end
end

--[[ Public API function to get basic information about a Caelum map proxy. ]]
function Caelum.get_map_info(map_proxy)
    if type(map_proxy) ~= "table" or not rawget(map_proxy, "__map_data__") then return nil end
    local raw_map = rawget(map_proxy, "__map_data__")
    local count = 0
    for _ in pairs(raw_map) do count = count + 1 end
    
    return {
        size = count,
        key_type = rawget(map_proxy, "__key_type_name__"),
        value_type = rawget(map_proxy, "__value_type_name__"),
        parent_field = rawget(map_proxy, "__parent_field_name__"),
        parent_instance = rawget(map_proxy, "__parent_instance__")
    }
end


-- Internal list of base type names supported by Caelum.
local base_types = {
    "float", "int", "bool", "string", "reference", "enum", "struct", "class", "array"
}

-- A global registry for all defined Enum types.
Caelum.Enums = {}

-- A registry for primitive type handlers.
local Primitives = {}
Caelum.Primitives = Primitives

-- Helper function to register a primitive type.
local function primitive(name)
    local t = { __caelum_type = "primitive", __type_name = name }
    Primitives[name] = t
    return t
end

-- Register the built-in primitive types.
primitive("int")
primitive("float") 
primitive("bool")
primitive("string")

-- Create convenient public aliases for the primitive types (e.g., Caelum.Int).
Caelum.Int = Primitives.int
Caelum.Float = Primitives.float
Caelum.Bool = Primitives.bool
Caelum.String = Primitives.string

-- A global registry for all defined Caelum types (structs and classes).
-- This allows resolving types by name.
Caelum._type_registry = {}

-- A global flag to enable or disable validation.
-- Can be turned off in performance-critical sections of code.
Caelum._validation_enabled = true

--[[
Public API to globally enable or disable Caelum's validation.
Disabling validation can improve performance but sacrifices type safety.

@param enabled (boolean) `true` to enable validation, `false` to disable.
]]
function Caelum.setValidationEnabled(enabled)
    Caelum._validation_enabled = enabled
end

-- Forward declaration needed for mutual recursion.
local precompute_class_metadata

--[[
Registers a type constructor in the Caelum registry and also makes it a global variable.
This makes the type easily accessible from anywhere in the Lua state.

@param type_name (string) The name of the type.
@param type_constructor (table) The Caelum constructor table (the one with the `.new` method).
@return (table) The type constructor.
]]
local function register_type_global(type_name, type_constructor)
    Caelum._type_registry[type_name] = type_constructor
    _G[type_name] = type_constructor -- Make it global

    if type_constructor.__class_table then
        precompute_class_metadata(type_constructor.__class_table)
    end

    return type_constructor
end

--[[
Registers a type constructor in the Caelum registry only (does not make it global).

@param type_name (string) The name of the type.
@param type_constructor (table) The Caelum constructor table.
@return (table) The type constructor.
]]
local function register_type(type_name, type_constructor)
    Caelum._type_registry[type_name] = type_constructor

    if type_constructor.__class_table then
        precompute_class_metadata(type_constructor.__class_table)
    end

    return type_constructor
end

-- A cache for the metatables of Caelum instances (structs/classes).
-- Weak values ('v') ensure that if a class is no longer used, its metatable can be GC'd.
local metatable_cache = setmetatable({}, { __mode = "v" })

--[[
Validates a value against the rules defined in a field's metadata.
This is used by `__newindex` before assigning a value.

@param instance (table) The instance the field belongs to (for context in validators).
@param field_name (string) The name of the field.
@param value (*) The value to validate.
@param field_meta (table) The metadata for the field.
@return (boolean) `true` if valid, `false` otherwise.
@return (table) A list of error messages if invalid.
]]
function Caelum.validate_field(instance, field_name, value, field_meta)

    if not Caelum._validation_enabled then
        return true, {}
    end

    local errors = {}
    
    if field_meta.is_required and (value == nil or (type(value) == "string" and value == "")) then
        table.insert(errors, field_name.." is required")
    end

    if value ~= nil and (field_meta.__type == "float" or field_meta.__type == "int") then
        if field_meta.minval and value < field_meta.minval then
            table.insert(errors, field_name.." must be >= "..tostring(field_meta.minval))
        end
        if field_meta.maxval and value > field_meta.maxval then
            table.insert(errors, field_name.." must be <= "..tostring(field_meta.maxval))
        end
    end
    
    if value ~= nil and field_meta.__type == "enum" and field_meta.enum_values then
       local valid = false
        for _, enum_val in ipairs(field_meta.enum_values) do
            if value == enum_val then valid = true; break end
        end
        if not valid then
            table.insert(errors, field_name.." has invalid value '"..tostring(value).."'. Must be one of: "..table.concat(field_meta.enum_values, ", "))
        end
    end

    if field_meta.validate_fn then
        local pcall_returns = { pcall(field_meta.validate_fn, value, instance) }
        local pcall_ok = pcall_returns[1]
        local validation_success = pcall_returns[2]
        local error_message = pcall_returns[3]

        if not pcall_ok then
            table.insert(errors, "Validator script error: " .. tostring(validation_success))
        elseif not validation_success then
            table.insert(errors, error_message or (field_name .. " validation failed"))
        end
    end
    
    return #errors == 0, errors
end

--[[
Validates an entire instance by checking all its fields.
Also calls the class-level `__validate` method if it exists.

@param instance (table) The instance to validate.
@return (boolean) `true` if the instance is valid.
@return (table) A list of all validation errors.
]]
function Caelum.validate_instance(instance)

    if not Caelum._validation_enabled then
        return true, {}
    end

    local all_errors = {}
    local class_table = rawget(getmetatable(instance) or {}, "__class_table")
    if not class_table then
        table.insert(all_errors, "Not a valid Caelum instance.")
        return false, all_errors
    end

    local fields = rawget(class_table, "__fields__")
    if fields then
        for field_name, field_meta in pairs(fields) do
            local value = instance[field_name]
            local ok, errors = Caelum.validate_field(instance, field_name, value, field_meta)
            if not ok then
                for _, err in ipairs(errors) do
                    table.insert(all_errors, err)
                end
            end
        end
    end
    
    local validate_func = rawget(class_table, "__validate")
    if validate_func then
        local ok, err = pcall(validate_func, instance)
        if not ok then
            table.insert(all_errors, "Instance-level validator script failed: " .. tostring(err))
        elseif type(err) == "string" then
            table.insert(all_errors, "Instance validation failed: " .. err)
        end
    end
    
    return #all_errors == 0, all_errors
end

--[[
Creates the `__newindex` metamethod for a Caelum class/struct.
It's called every time a field is assigned a value (e.g., `instance.my_field = 10`).

@param class_table (table) The internal definition table for the class.
@return (function) The `__newindex` function.
]]
local function create_validating_newindex(class_table)
    return function(instance, field_name, value)

        if not Caelum._validation_enabled then
            local data_storage = rawget(instance, "__data_storage__")
            if not data_storage then
                data_storage = {}
                rawset(instance, "__data_storage__", data_storage)
            end
            data_storage[field_name] = value
            return
        end

        local current_mt = getmetatable(instance)
        if not current_mt or rawget(current_mt, "__class_table") == nil then
            setmetatable(instance, get_cached_metatable(class_table))
        end

        local fields = rawget(class_table, "__fields__")
        local field_meta_table = fields and fields[field_name]

        if field_meta_table.is_readonly then
            local current_value = Caelum.get_field_value(instance, field_name)
            if current_value ~= nil then
                error("Field '" .. field_name .. "' is readonly")
            end
        end

        if field_meta_table then
            local expected_type = field_meta_table.__type
            
            local is_nullable = field_meta_table.is_nullable
            local value_type = type(value)
            local type_mismatch = false

            if is_nullable and value == nil then
                type_mismatch = false
            elseif expected_type == "struct" and value_type == "table" then
                local value_mt = getmetatable(value)
                local is_caelum_instance = value_mt and rawget(value_mt, "__class_table") ~= nil
                if not is_caelum_instance then
                    local constructor = field_meta_table.__type_table 
                    value = safe_construct(constructor, value, expected_type)
                end

                if value then
                    local actual_type_display = Caelum.get_name(value)
                    local expected_type_name = field_meta_table.__type_name
                    if actual_type_display ~= expected_type_name then
                        type_mismatch = true 
                    end 
                end
            elseif expected_type == "class" and value_type == "table" then
                local value_mt = getmetatable(value)
                local is_caelum_instance = value_mt and rawget(value_mt, "__class_table") ~= nil
                if not is_caelum_instance then
                    local constructor = field_meta_table.__type_table 

                    type_mismatch = not Caelum.issubclass(constructor, field_meta_table.__type_table)

                    if not type_mismatch then 
                        value = safe_construct(constructor, value, expected_type)
                    end
                end

                if value and not type_mismatch then
                    type_mismatch = not Caelum.instanceof(value, field_meta_table.__type_table)
                end

            elseif expected_type == "array" and value_type == "table" then
                local element_type_info = field_meta_table.__type_table
                local element_type_name = field_meta_table.__type_name

                local max_index = 0
                local non_numeric_keys = {}

                local array_data = rawget(value, "__array_data__") or value

                if type(array_data) ~= "table" then
                    error(string.format("Type mismatch for field '%s': Expected an array (table), got %s", field_name, type(value)))
                end

                for k, v in pairs(array_data) do
                    if type(k) == "number" and k > 0 and k == math.floor(k) then
                        max_index = math.max(max_index, k)
                    else
                        table.insert(non_numeric_keys, tostring(k))
                    end
                end
                
                if #non_numeric_keys > 0 then
                    error(string.format("Array field '%s' contains non-numeric keys: %s", 
                        field_name, table.concat(non_numeric_keys, ", ")))
                end
                value = create_array_proxy(array_data, element_type_info, element_type_name, field_meta_table, instance, field_name)
                type_mismatch = false
            elseif expected_type == "map" and value_type == "table" then
                if not rawget(value, "__map_data__") then
                    value = create_map_proxy(
                        value,
                        field_meta_table.__key_type_table,
                        field_meta_table.__key_type_name,
                        field_meta_table.__value_type_table,
                        field_meta_table.__value_type_name,
                        field_meta_table,
                        instance,
                        field_name
                    )
                end
                type_mismatch = false
            elseif expected_type == "int" then
                type_mismatch = value_type ~= "number" or value ~= math.floor(value)
            elseif expected_type == "float" then
                type_mismatch = value_type ~= "number"
            elseif expected_type == "bool" then
                type_mismatch = value_type ~= "boolean"
            elseif expected_type == "string" then
                type_mismatch = value_type ~= "string"
            elseif expected_type == "reference" then
                type_mismatch = not (value == nil or value_type == "table" or value_type == "userdata" or value_type == "thread" or value_type == "function")
            elseif expected_type == "enum" then
                type_mismatch = value_type ~= "string" and value_type ~= "number"
            else
                local actual_type_name = Caelum.get_name(value)
                if actual_type_name == "Unknown" then
                    type_mismatch = value_type ~= expected_type
                    type_mismatch = actual_type_name ~= field_meta_table.__type_name
                end
            end

            if type_mismatch then
                local actual_type_display = value_type
                if value_type == "table" then
                    
                    local instance_mt = getmetatable(value)
                    local instance_class_table = instance_mt and rawget(instance_mt, "__class_table")
                    if instance_class_table and instance_class_table.__name then
                        actual_type_display = instance_class_table.__name
                    end
                end
                error("Type mismatch for field '" .. field_name .. "': Expected '" .. (field_meta_table.__type_name or expected_type) .. "', got '" .. actual_type_display .. "'") --
            end

            local valid, errors = Caelum.validate_field(instance, field_name, value, field_meta_table)
            if not valid then
                error("Validation failed for field '" .. field_name .. "': " .. table.concat(errors, "; "))
            end
        end
        
        local data_storage = rawget(instance, "__data_storage__")
        if not data_storage then
            data_storage = {}
            rawset(instance, "__data_storage__", data_storage)
        end
        data_storage[field_name] = value

        if not rawget(instance, "__is_constructing") then
            local on_field_change = field_meta_table.on_field_change
            if on_field_change and type(on_field_change) == "function" then
                on_field_change(instance)
            end 
        end 
    end
end

function Caelum.setValidationLevel(level)
    if type(level) == "string" then
        level = Caelum._validation_levels[level:lower()] or Caelum._validation_levels.strict
    end
    
    if level == Caelum._current_validation_level then
        return
    end

    Caelum._current_validation_level = level
    Caelum._validation_enabled = level > Caelum._validation_levels.none
end

--[[
Creates the `__index` metamethod for a Caelum class/struct.
This is called when a field is accessed (e.g., `local x = instance.my_field`).
The lookup order is:
1. The instance's private data storage (`__data_storage__`).
2. Methods defined in the class table.
3. "Simple fields" (non-Caelum fields) defined in the class table.

@param class_table (table) The internal definition table for the class.
@return (function) The `__index` function.
]]
local function create_validating_index(class_table)
    return function(instance, field_name)
        if field_name == "__class_table__" then
            return class_table
        end

        local data_storage = rawget(instance, "__data_storage__")
        if data_storage and data_storage[field_name] ~= nil then
          return data_storage[field_name]
        end

        local current_class = class_table
        while current_class do

            local class_method = rawget(current_class, field_name)
            if class_method ~= nil then
                return class_method
            end
            
            local simple_fields = rawget(current_class, "__simple_fields__")
            if simple_fields and simple_fields[field_name] ~= nil then
                return simple_fields[field_name]
            end
            
            current_class = rawget(current_class, "__base_class") and 
                          rawget(current_class, "__base_class").__class_table
        end
        
        -- Field not found.
        return nil
    end
end

--[[
Pre-computes and caches metadata for a class when it's first defined.
This avoids doing expensive lookups every time an instance is created or a field is accessed.

@param class_table (table) The class definition table to process.
]]
function precompute_class_metadata(class_table)
    local class_name = class_table.__name

    -- If the metatable for this class is already cached, we're done.
    if metatable_cache[class_name] then
        return
    end

    -- Create and cache the metatable.
    metatable_cache[class_name] = {
        __index = create_validating_index(class_table),
        __newindex = create_validating_newindex(class_table),
        __class_table = class_table,
        __tostring = function(instance)
            return string.format("<%s: %p>", class_name, instance)
        end,
        __eq = function(a, b)
            return rawequal(a, b)
        end
    }
end

--[[
Retrieves the cached metatable for a given class. If it doesn't exist,
it triggers the pre-computation step.

@param class_table (table) The class definition.
@return (table) The cached metatable.
]]
local function get_cached_metatable(class_table)
    local class_name = class_table.__name
    if not metatable_cache[class_name] then
        precompute_class_metadata(class_table)
    end
    return metatable_cache[class_name]
end

--[[
    @param class_table (table) The class definition.
    @param init_values_from_user (table) [Optional] A table of initial values for fields.
    @return (table) The new Caelum instance.
]]
local function instance_constructor(class_table, init_values_from_user) 
    
    local instance = {}
    
    rawset(instance, "__is_constructing", true)

    rawset(instance, "__data_storage__", {})
    setmetatable(instance, get_cached_metatable(class_table))

    local is_table_init = type(init_values_from_user) == "table"

    local fields = rawget(class_table, "__fields__")
    if fields then
        for field_name, field_meta in pairs(fields) do
            if is_table_init and init_values_from_user[field_name] ~= nil then
                instance[field_name] = init_values_from_user[field_name]
            else
                local field_type = field_meta.__type
                local default_value = field_meta.__default_value

                local value_to_assign
                if type(default_value) == "table" then
                    value_to_assign = deep_copy(default_value)
                else
                    value_to_assign = default_value
                end

                if (field_type == "struct" or field_type == "class") then
                    local constructor = field_meta.__type_table
                    instance[field_name] = safe_construct(constructor, value_to_assign, field_type)
                elseif field_type == "array" then
                    local element_type_info = field_meta.__type_table
                    local element_type_name = field_meta.__type_name
                    instance[field_name] = create_array_proxy(value_to_assign, element_type_info, element_type_name, field_meta, instance, field_name)
                elseif field_type == "map" then
                    instance[field_name] = create_map_proxy(
                        value_to_assign,
                        field_meta.__key_type_table,
                        field_meta.__key_type_name,
                        field_meta.__value_type_table,
                        field_meta.__value_type_name,
                        field_meta,
                        instance,
                        field_name
                    )
                else
                    instance[field_name] = value_to_assign
                end
            end
        end
    end

    local simple_fields = rawget(class_table, "__simple_fields__")
    if simple_fields then
        for k, v in pairs(simple_fields) do
            if instance[k] == nil then 
                instance[k] = v
            end
        end
    end

    local current_class = class_table
    while current_class do
        local init_func = rawget(current_class, "__init")
        if init_func and type(init_func) == "function" then
            init_func(instance, init_values_from_user)
        end
        current_class = rawget(current_class, "__base_class") and rawget(current_class, "__base_class").__class_table
    end

    local validate_func = rawget(class_table, "__validate")
    if validate_func and type(validate_func) == "function" then
        validate_func(instance)
    end

    rawset(instance, "__is_constructing", nil)

    return instance
end

--[[
The base factory for all field types.
It creates a table holding the field's metadata and provides chainable
methods to configure it (e.g., `.title()`, `.min()`, `.validator()`).

@param field_type (string) The base type of the field (e.g., "int", "string", "array").
@param default_value (*) The default value for this field.
@return (table) A field definition table.
]]
local function base_field(field_type, default_value)
    local field = {
        __type = field_type,
        __default_value = default_value,
        __is_caelum_field = true
    }
    
    function field.title(val) field.field_title = val; return field end
    function field.desc(val) field.description = val; return field end
    function field.min(val) field.minval = val; return field end
    function field.max(val) field.maxval = val; return field end
    function field.range(min_val, max_val) field.minval = min_val; field.maxval = max_val; return field end
    function field.required() field.is_required = true; return field end
    function field.readonly() field.is_readonly = true; return field end
    function field.hidden() field.is_hidden = true; return field end
    function field.validator(fn) field.validate_fn = fn; return field end
    function field.nullable() field.is_nullable = true; return field end
    function field.category(category) field.categ = category; return field end
    function field.on_change(event_to_file) field.on_field_change = event_to_file; return field end 
    
    return setmetatable(field, {
        __call = function(tbl, props)
            for k, v in pairs(props) do
                rawset(tbl, k, v)
            end
            return tbl
        end
    })
end

--[[
Helper function to determine if a value exists in a list.
@param list (table) The list to search in.
@param val (*) The value to find.
@return (boolean) True if the value is in the list.
]]
local function tbl_contains(list, val)
    for _, v in ipairs(list) do
        if v == val then return true end
    end
    return false
end

local function precompute_field_metadata(class_table)
    local computed_fields = {}
    local fields = class_table.__fields__
    
    for field_name, field_meta in pairs(fields) do
        computed_fields[field_name] = {
            type = field_meta.__type,
            default_value = field_meta.__default_value,
            is_struct = field_meta.__type == "struct",
            is_class = field_meta.__type == "class",
            is_array = field_meta.__type == "array",
            constructor = field_meta.__type_table,
            validator = field_meta.validate_fn
        }
    end
    
    class_table.__computed_fields__ = computed_fields
end

--[[
Processes the fields definition table provided by the user when creating a class or struct.
It separates Caelum-defined fields from simple Lua fields/methods and stores them
in the appropriate internal tables (`__fields__` or `__simple_fields__`).

@param name (string) The name of the class being defined.
@param class_table (table) The class definition table to populate.
@param fields_definition (table) The user-provided table of fields.
]]
local function process_fields(name, class_table, fields_definition)
    if type(fields_definition) ~= "table" then return end

    for field_name, field_value in pairs(fields_definition) do
        if type(field_value) == "table" and field_value.__is_caelum_field then
            class_table.__fields__[field_name] = field_value
            field_value.__field_name_for_validation = field_name
            if not field_value.__type_name then
                field_value.__type_name = field_value.__type
            end
            
        elseif field_name ~= "__init" and field_name ~= "__validate" and not array_handlers[field_name] then
            class_table[field_name] = field_value
        end
    end
end

function Caelum.export_to_global(name, constructor)
    _G[name] = constructor
    return constructor
end

function Caelum.on_field_changed(instance, field_name, callback)
    local callbacks = rawget(instance, "__field_callbacks__") or {}
    callbacks[field_name] = callbacks[field_name] or {}
    table.insert(callbacks[field_name], callback)
    rawset(instance, "__field_callbacks__", callbacks)
end

function Caelum.field(type_definition, default_value)
    if type(type_definition) == "string" then
        local constructor = Caelum[type_definition]
        if type(constructor) == "function" then
            local test_field = safe_construct(constructor)
            if test_field and test_field.__is_caelum_field then
                return safe_construct(constructor, default_value)
            end
        end

        error("Caelum.field: Unsupported primitive type or unregistered class/struct name: '" .. tostring(type_definition) .. "'")
        
    elseif type(type_definition) == "table" then
        local caelum_type = type_definition.__caelum_type

        if caelum_type == "primitive" then
            local type_name = type_definition.__type_name
            local constructor = Caelum[type_name]
            if type(constructor) == "function" then
                return safe_construct(constructor, default_value)
            end

        elseif caelum_type == "struct" then
            return Caelum.struct_field(type_definition, default_value)

        elseif caelum_type == "class" then
            return Caelum.class_field(type_definition, default_value)

        elseif type_definition.values and type_definition.name then
            return Caelum.enum_field(type_definition, default_value or type_definition.default)
        end
    end

    error("Caelum.field: Invalid type passed. Expected a primitive name (e.g., 'string'), a primitive type (e.g., Caelum.String), or a Caelum class/struct/enum definition.")
end

--[[
Creates an Enum definition.

@param name (string) The global name for this enum.
@param values (table) An array of string or number values for the enum.
@param config (table) [Optional] Configuration, e.g., `{ default = "value" }`.
@return (table) The enum definition table.
]]
function Caelum.enum(name, values, config)
    config = config or {}
    local enum_def = {
        name = name,
        values = values,
        default = config.default or values[1],
        description = config.description or "",
        is_valid = function(value)
            for _, v in ipairs(values) do
                if v == value then return true end
            end
            return false
        end,
        get_index = function(value)
            for i, v in ipairs(values) do
                if v == value then return i end
            end
            return nil
        end,
        get_next = function(value)
            local idx = Caelum.Enums[name].get_index(value)
            if idx and idx < #values then
                return values[idx + 1]
            end
            return values[1]
        end
    }
    
    -- Register the enum and make it globally available.
    Caelum.Enums[name] = enum_def
    _G[name] = enum_def
    return enum_def
end

--[[
Defines a new Struct type.

Usage:
MyVector = Caelum.struct "MyVector" {
    x = Caelum.float(),
    y = Caelum.float(),
}
local vec = MyVector.new({ x = 10, y = 20 })

@param name (string) The name of the struct.
@return (function) A function that takes the fields definition table.
]]
function Caelum.struct(name)
    return function(fields_definition)
        local class_table = {
            __name = name,
            __fields__ = {},
            __caelum_class_table_type = "struct",
            __is_caelum_type = true
        }

        process_fields(name, class_table, fields_definition)

        if type(fields_definition) == "table" and fields_definition.__init then
            class_table.__init = fields_definition.__init
        end
        
        local constructor = function(self, init_values)
            return instance_constructor(class_table, init_values)
        end

        local public_constructor_table = {
            new = constructor,
            __type_name = name,
            __caelum_type = "struct",
            __class_table = class_table
        }
        
        if not fields_definition.__export_global or (fields_definition.__export_global and fields_definition.__export_global == true) then
            return register_type_global(name, public_constructor_table)
        elseif not fields_definition.__export_global and fields_definition.__export_global == false then
            return register_type(name, public_constructor_table)
        end
    end
end

--[[
Defines a new Class type.

Usage:
MyCharacter = Caelum.class "MyCharacter" {
    name = Caelum.string "Player",
    health = Caelum.int(100),
    
    take_damage = function(self, amount)
        self.health = self.health - amount
    end
}
local char = MyCharacter.new()
char:take_damage(10)

@param name (string) The name of the class.
@param base_class (table) [Optional] The base class to inherit from.
@return (function) A function that takes the fields definition table.
]]
function Caelum.class(name, base_class)
    return function(fields_definition)
        local class_table = {
            __name = name,
            __fields__ = {},
            __simple_fields__ = {},
            __caelum_class_table_type = "class", -- Marker
            __is_caelum_type = true,
            __base_class = base_class
        }

        if base_class then

            if base_class.__is_caelum_type ~= true then 
                error("Base class given is not a Caelum Class")
            end

            setmetatable(class_table, { __index = base_class.__class_table })
            
            if base_class.__class_table.__init then
                class_table.super = function(self, init_values)
                    base_class.__class_table.__init(self, init_values)
                end
            else
                class_table.super = function(self, init_values) end
            end

            for k, v in pairs(base_class.__class_table.__fields__) do
                class_table.__fields__[k] = deep_copy(v)
            end

            -- Copy simple fields (methods and non-Caelum fields) from base class
            for k, v in pairs(base_class.__class_table.__simple_fields__ or {}) do
                if not class_table.__simple_fields__[k] then
                    class_table.__simple_fields__[k] = deep_copy(v)
                end
            end

            -- Copy methods from base class
            for k, v in pairs(base_class.__class_table) do
                if not class_table[k] and type(v) == "function" and 
                   k ~= "__index" and k ~= "__newindex" and 
                   k ~= "__fields__" and k ~= "__simple_fields__" then
                    class_table[k] = v
                end
            end
        end

        process_fields(name, class_table, fields_definition)

        rawset(class_table, "instanceof", function(self, Class)
            return Caelum.instanceof(self, Class)
        end)


        if type(fields_definition) == "table" then
            if fields_definition.__init then class_table.__init = fields_definition.__init end
            if fields_definition.__validate then class_table.__validate = fields_definition.__validate end
        end

        local constructor = function(self, init_values_from_user) 
            return instance_constructor(class_table, init_values_from_user)
        end
        
        local public_constructor_table = {
            new = constructor,
            __type_name = name,
            __caelum_type = "class",
            __class_table = class_table
        }
        
        setmetatable(public_constructor_table, {__index = class_table})
        
        if not fields_definition.__export_global or (fields_definition.__export_global and fields_definition.__export_global == true) then
            return register_type_global(name, public_constructor_table)
        elseif not fields_definition.__export_global and fields_definition.__export_global == false then
            return register_type(name, public_constructor_table)
        end
    end
end


--[[ Creates a float field definition. ]]
function Caelum.float(default_value)
    return base_field("float", default_value or 0.0)
end

--[[ Creates an integer field definition. ]]
function Caelum.int(default_value)
    return base_field("int", default_value or 0)
end

--[[ Creates a boolean field definition. ]]
function Caelum.bool(default_value)
    return base_field("bool", default_value or false)
end

--[[ Creates a string field definition. ]]
function Caelum.string(default_value)
    return base_field("string", default_value or "")
end


function Caelum.reference(default_value)
    local field = base_field("reference", default_value)
    return setmetatable(field, {
        __call = function(tbl, props)
            for k, v in pairs(props) do
                rawset(tbl, k, v)
            end
            return tbl
        end
    })
end

--[[ Creates a field for an enum type. ]]
function Caelum.enum_field(enum_def, default_value)
    local field
    if type(enum_def) == "string" then
        local registered_enum = Caelum.Enums[enum_def]
        if not registered_enum then error("Enum not found: " .. enum_def) end
        field = base_field("enum", default_value or registered_enum.default)
        field.enum_values = registered_enum.values
        field.__type_name = enum_def
    elseif type(enum_def) == "table" and enum_def.values then
        field = base_field("enum", default_value or enum_def.default)
        field.enum_values = enum_def.values
        field.__type_name = enum_def.name
    else
        error("Invalid enum definition for field.")
    end
    return field
end

--[[ Creates a field for a nested struct. ]]
function Caelum.struct_field(struct_constructor, default_value)
    local field = base_field("struct", default_value)
    field.__type_table = struct_constructor
    field.__type_name = struct_constructor.__type_name
    return field
end

--[[ Creates a field for a nested class. ]]
function Caelum.class_field(class_constructor, default_value)
    local field = base_field("class", default_value)
    field.__type_table = class_constructor
    field.__type_name = class_constructor.__type_name
    return field
end

--[[ Creates a field for an array of a specific type. ]]
function Caelum.array(element_type, default_values)
    local field = base_field("array", default_values or {})
    
    if type(element_type) == "string" then
        local primitive_info = Primitives[element_type]
        if primitive_info then
            field.__type_name = element_type 
            field.__type_table = nil
        else
            local registered_type = Caelum._type_registry[element_type] or _G[element_type]
            if registered_type then
                field.__type_name = registered_type.__type_name
                field.__type_table = registered_type
            else
                error("Type not found for array element: " .. element_type)
            end
        end
    elseif type(element_type) == "table" and element_type.__caelum_type then
        field.__type_name = element_type.__type_name
        field.__type_table = element_type
    else
        error("Invalid element type for array. Must be a primitive name or a Caelum type.")
    end
    
    return field
end

function Caelum.Array(element_type, initial_values)
    local element_type_info = {
        name = element_type.__type_name or tostring(element_type),
        constructor = element_type
    }

    local proxy = create_array_proxy(
        initial_values or {},
        element_type_info.constructor,
        element_type_info.name
    )

    return proxy
end


--[[ Creates a field for a map of a specific key and value type. ]]
function Caelum.map(key_type, value_type, default_values)
    local field = base_field("map", default_values or {})

    local function resolve_type_info(type_def, type_name_for_error)
        local info = { name = "unknown", constructor = nil }
        if type(type_def) == "string" then
            if Primitives[type_def] then
                info.name = type_def
            else
                local registered_type = Caelum._type_registry[type_def] or _G[type_def]
                if registered_type then
                    info.name = registered_type.__type_name
                    info.constructor = registered_type
                else
                    error("Type not found for map " .. type_name_for_error .. ": " .. type_def)
                end
            end
        elseif type(type_def) == "table" and type_def.__caelum_type then
            info.name = type_def.__type_name
            info.constructor = type_def
        else
            error("Invalid type for map " .. type_name_for_error .. ". Must be a primitive name or a Caelum type.")
        end
        return info
    end

    local key_type_info = resolve_type_info(key_type, "key")
    local value_type_info = resolve_type_info(value_type, "value")

    field.__key_type_name = key_type_info.name
    field.__key_type_table = key_type_info.constructor
    field.__value_type_name = value_type_info.name
    field.__value_type_table = value_type_info.constructor
    field.__type_name = string.format("map<%s, %s>", key_type_info.name, value_type_info.name)

    return field
end

function Caelum.Map(key_type, value_type, initial_values)
    local key_type_info = {
        name = key_type.__type_name or tostring(key_type),
        constructor = key_type
    }
    local value_type_info = {
        name = value_type.__type_name or tostring(value_type),
        constructor = value_type
    }

    local proxy = create_map_proxy(
        initial_values or {},
        key_type_info.constructor,
        key_type_info.name,
        value_type_info.constructor,
        value_type_info.name
    )

    return proxy
end


--------------------------------------------------------------------------------
-- REFLECTION AND UTILITY FUNCTIONS
--------------------------------------------------------------------------------

-- A cache for field metadata to speed up repeated lookups.
local field_info_cache = setmetatable({}, { __mode = "k" })

--[[
Gets detailed information about a specific field of a Caelum instance.

@param instance (table) The Caelum instance.
@param field_name (string) The name of the field to inspect.
@return (table|nil) A table containing metadata like title, description, type, min/max values, etc.
]]
function Caelum.get_field_info(instance, field_name)
    if type(instance) ~= "table" then
        error("get_field_info expects a table instance, got " .. type(instance))
    end

    local class_table = rawget(getmetatable(instance) or {}, "__class_table")
    if not class_table then return nil end

    local cache_key = class_table.__name .. ":" .. field_name
    if field_info_cache[cache_key] then
        return field_info_cache[cache_key]
    end

    local field_meta = (rawget(class_table, "__fields__") or {})[field_name]
    if not field_meta then return nil end

    local info = {}
    info.name = field_name
    info.title = field_meta.field_title or field_name
    info.description = field_meta.description or ""
    info.type = field_meta.__type or "unknown"
    info.subType = field_meta.__type_name or ""
    info.category = field_meta.categ or "General"
    info.hasDefaultValue = field_meta.__default_value ~= nil
    info.defaultValue = field_meta.__default_value
    info.min = field_meta.minval
    info.max = field_meta.maxval
    info.enumValues = field_meta.enum_values or {}
    info.hidden = field_meta.is_hidden or false
    info.readonly = field_meta.is_readonly or false
    
    field_info_cache[cache_key] = info
    return info
end

--[[
Gets the value of a field from an instance.

@param instance (table) The Caelum instance.
@param field_name (string) The name of the field.
@return (*) The value of the field.
]]
function Caelum.get_field_value(instance, field_name)
    return instance[field_name]
end

--[[
Sets the value of a field on an instance.
This is a safe way to set a value, as it will trigger the `__newindex`
metamethod which handles all validation.

@param instance (table) The Caelum instance.
@param field_name (string) The name of the field.
@param value (*) The new value to set.
]]
function Caelum.set_field_value(instance, field_name, value)
    instance[field_name] = value
end

function Caelum.set_field_change_callback(class_table, callback)
    class_table.__on_field_changed__ = callback
end

function Caelum.debug_instance_data(instance)
    local data_storage = rawget(instance, "__data_storage__")
    print("=== Instance Data Storage ===")
    if data_storage then
        for k, v in pairs(data_storage) do
            print(k, "=", v)
        end
    else
        print("No data storage found")
    end
    print("=============================")
end

function Caelum.call_method(instance, method_name, ...)
    local mt = getmetatable(instance)
    if mt and mt.__index then
        local method = mt.__index[method_name]
        if type(method) == "function" then
            return { pcall(method, instance, ...) }
        end
    end
    error("Method '" .. method_name .. "' not found or not a function for instance of type " .. Caelum.get_name(instance))
end

--[[
Gets information for all defined fields of a Caelum instance.

@param instance (table) The Caelum instance.
@return (table) A map where keys are field names and values are field info tables.
]]
function Caelum.get_all_fields(instance)
    local fields_info = {}
    local class_table = rawget(getmetatable(instance) or {}, "__class_table")
    if class_table then
        local fields_data = rawget(class_table, "__fields__")
        if fields_data then
            for field_name, _ in pairs(fields_data) do
                fields_info[field_name] = Caelum.get_field_info(instance, field_name)
            end
        end
    end
    return fields_info 
end

--[[
Gets a list of unique category names used by the fields of an instance.

@param instance (table) The Caelum instance.
@return (table) A list of category name strings.
]]
function Caelum.get_all_categories(instance)
    local categories = {}
    local categories_set = {}
    local allFields = Caelum.get_all_fields(instance)
    for _, info in pairs(allFields) do
        categories_set[info.category] = true
    end

    for cat_name, _ in pairs(categories_set) do
        table.insert(categories, cat_name)
    end
    table.sort(categories) -- Sort for consistent order.
    return categories
end

--[[
Checks if the given instance is an instance of a Caelum Class
@param instance (table) The instance to check
@param Class (table|string) The supposed Class of the instance
@return (boolean)  
]]
function Caelum.instanceof(instance, Class)
    if type(instance) ~= "table" then return false end
    local instance_mt = getmetatable(instance)
    if not instance_mt then return false end

    local instance_class_table = rawget(instance_mt, "__class_table")
    if not instance_class_table then return false end

    if type(Class) == "string" then
        Class = Caelum._type_registry[Class] or _G[Class]
        if not Class then return false end
    end
    
    if type(Class) ~= "table" or not Class.__is_caelum_type or not Class.__class_table then
        return false
    end
    
    local target_class_table = Class.__class_table
    
    local current_class = instance_class_table
    
    while current_class do
        if current_class == target_class_table then
            return true
        end
        
        local base_class = rawget(current_class, "__base_class")
        current_class = base_class and base_class.__class_table
    end
    
    return false
end

--[[
Checks if the given class is a subclass of another Caelum Class
@param instance (table) The class to check
@param Class (table|string) The base Class
@return (boolean)  
]]
function Caelum.issubclass(derived_class, base_class_or_name)
    if type(derived_class) ~= "table" or not derived_class.__is_caelum_type or not derived_class.__caelum_class_table_type == "class" then
        return false
    end

    local target_base_class_table

    if type(base_class_or_name) == "string" then
        target_base_class_table = Caelum._type_registry[base_class_or_name] or _G[base_class_or_name]
        if not target_base_class_table then
            return false
        end
    else
        target_base_class_table = base_class_or_name
    end

    if type(target_base_class_table) ~= "table" or not target_base_class_table.__is_caelum_type or not target_base_class_table.__caelum_class_table_type == "class" then
        return false
    end
    
    local current_class = derived_class
    
    while current_class do
        if current_class == target_base_class_table then
            return true
        end
        local base_class = rawget(rawget(current_class, "__class_table"), "__base_class")
        
        current_class = base_class
    end
    
    return false
end

--[[
Gets the Caelum type of an instance ("struct", "class", or "unknown").

@param instance (table) The object to inspect.
@return (string) The Caelum type name.
]]
function Caelum.get_type(instance)
    if type(instance) ~= "table" then return "unknown" end
    local class_table = rawget(getmetatable(instance) or {}, "__class_table")
    return class_table and class_table.__caelum_class_table_type or "unknown"
end

--[[
Gets the specific name of a Caelum instance (e.g., "MyVector", "Player").

@param instance (table) The object to inspect.
@return (string) The instance's defined name, or "Unknown".
]]
function Caelum.get_name(instance)
    if type(instance) ~= "table" then return "Unknown" end
    local class_table = rawget(getmetatable(instance) or {}, "__class_table")
    return class_table and class_table.__name or "Unknown"
end


-- TODO: needs to be revised, this was an old implementation for the cpp api, now it needs to be 
--       made consistent with the rest of the framework
function Caelum.create_instance(typeName, init_values)
    local global_type = _G[typeName]
    if global_type and global_type.new then
        local instance = safe_construct(global_type.new, init_values, typeName)
        if getmetatable(instance) == nil then
            setmetatable(instance, { __index = global_type })
        end
        return instance
    end
    error("Type not found: " .. typeName)
end

function Caelum.inspect(value, options)
    options = options or {}
    local depth = options.depth or math.huge
    local indent = options.indent or "  "
    local current_indent = options.current_indent or ""
    local seen = options.seen or {}

    if type(value) == "table" then
        if seen[value] then
            return seen[value]
        end
    end

    local typ = type(value)

    if typ == "string" then
        return string.format("%q", value)
    elseif typ == "table" and depth > 0 then
        if next(value) == nil then
            return "{}"
        end

        seen[value] = "{"

        local new_indent = current_indent .. indent
        local items = {}

        local i = 1
        while value[i] ~= nil do
            table.insert(items, new_indent .. Caelum.inspect(value[i], {
                depth = depth - 1,
                indent = indent,
                current_indent = new_indent,
                seen = seen
            }))
            i = i + 1
        end

        for k, v in pairs(value) do
            if type(k) ~= "number" or k < 1 or k >= i or math.floor(k) ~= k then
                local key
                if type(k) == "string" and string.match(k, "^[%a_][%a%d_]*$") then
                    key = k
                else
                    key = "[" .. Caelum.inspect(k, {
                        depth = depth - 1,
                        indent = indent,
                        current_indent = new_indent,
                        seen = seen
                    }) .. "]"
                end

                table.insert(items, new_indent .. key .. " = " .. Caelum.inspect(v, {
                    depth = depth - 1,
                    indent = indent,
                    current_indent = new_indent,
                    seen = seen
                }))
            end
        end

        seen[value] = "{\n" .. table.concat(items, ",\n") .. "\n" .. current_indent .. "}"
        return seen[value]
    elseif typ == "table" then
        return "{...}" 
    else
        return tostring(value)
    end
end


--------------------------------------------------------------------------------
-- Serialization / Deserialization 
--------------------------------------------------------------------------------

--[[
Serialize an instance of a Caelum type or a table in a pure lua-table. 
It handles nested types, array, maps and cycle-refs.

@param instance (*) The object to serialize.
@return (table) Pure lua Table representation of the instance.
]]
function Caelum.serialize(instance)
    local seen = {}

    local function serialize_recursive(value)
        if type(value) ~= "table" then
            return value
        end

        if seen[value] then
            return { __is_cycle = true, ref = tostring(value) }
        end
        seen[value] = true

        local result = {}
        
        if rawget(value, "__array_data__") then
            local raw_array = rawget(value, "__array_data__")
            for i = 1, #raw_array do
                table.insert(result, serialize_recursive(raw_array[i]))
            end
            
        elseif rawget(value, "__map_data__") then
            local raw_map = rawget(value, "__map_data__")
            for k, v in pairs(raw_map) do
                result[serialize_recursive(k)] = serialize_recursive(v)
            end

        elseif Caelum.get_name(value) ~= "Unknown" then
            result.__caelum_type_name = Caelum.get_name(value)
            result.data = {}
            
            local fields = Caelum.get_all_fields(value)
            for field_name, _ in pairs(fields) do
                result.data[field_name] = serialize_recursive(value[field_name])
            end
            
        else
            for k, v in pairs(value) do
                result[serialize_recursive(k)] = serialize_recursive(v)
            end
        end
        
        seen[value] = nil
        return result
    end

    return serialize_recursive(instance)
end

--[[
Deserialize a pure lua table into a Caelum instance.
Reconstruct the object through the field metadata.

@param data (table) The table to deserialize.
@return (*) The constructed Caelum instance.
@error If the type is not a Caelum Type.
]]
function Caelum.deserialize(data)

    local function deserialize_recursive(sub_data)
        if type(sub_data) ~= "table" then
            return sub_data
        end
        
        if sub_data.__caelum_type_name then
            local type_name = sub_data.__caelum_type_name
            local constructor = Caelum._type_registry[type_name]

            if not constructor or not constructor.new then
                error("Deserialization failed: Type '" .. type_name .. "' is not registered or has no .new() method.")
            end
            
            local instance = {}
            rawset(instance, "__is_constructing", true)
            rawset(instance, "__data_storage__", {})

            local class_table = constructor.__class_table
            setmetatable(instance, get_cached_metatable(class_table))
            if sub_data.data then
                for field_name, field_value in pairs(sub_data.data) do
                    local deserialized_value = deserialize_recursive(field_value)
                    rawget(instance, "__data_storage__")[field_name] = deserialized_value
                end
            end

            rawset(instance, "__is_constructing", nil)
            return instance
        elseif rawget(sub_data, "__is_cycle") then
            return sub_data.ref
        else
            local result = {}
            local is_array_like = true
            local max_index = 0
            for k, _ in pairs(sub_data) do
                if type(k) ~= "number" or k < 1 or k % 1 ~= 0 then
                    is_array_like = false
                    break
                end
                max_index = math.max(max_index, k)
            end
            if #sub_data ~= max_index then is_array_like = false end

            if is_array_like then
                for i = 1, #sub_data do
                    table.insert(result, deserialize_recursive(sub_data[i]))
                end
            else
                 for k, v in pairs(sub_data) do
                    result[deserialize_recursive(k)] = deserialize_recursive(v)
                end
            end
            return result
        end
    end

    return deserialize_recursive(data)
end

--------------------------------------------------------------------------------
-- Language Additions 
--------------------------------------------------------------------------------

-- found in the forum https://devforum.roblox.com/t/switch-case-in-lua/1758606/2 @Shoop goldenstein64
function switch(value)
    return function(cases)
        local case = cases[value] or cases.default
        if case then
            return case(value)
        else
            error(string.format("Unhandled case (%s)", value), 2)
        end
    end
end

Caelum.Error = Caelum.class("Error"){
    msg = Caelum.string("Unknown message").nullable(),
    stack_trace_string = Caelum.string("").nullable(),

    __init = function(self, init_values) 
        if init_values and init_values[1] then
            self.msg = init_values[1]
        elseif init_values and init_values.msg then 
            self.msg = init_values.msg
        end
    end,

    __tostring = function(self)
        return self:what()
    end,

    what = function(self)
        return string.format("ERROR: %s", self.msg)
    end,

    stack_trace = function(self)
        return self.stack_trace_string
    end
}

local try_catch_stack = {}

-- Function to throw an error 
function throw(err)
    local stack = debug.traceback("", 2)
    if #try_catch_stack > 0 then
        if type(err) ~= "table" or not debug.getmetatable(err) then
            err = Caelum.Error:new({msg = tostring(err), stack_trace_string = stack})
        end
        err.stack_trace_string = stack
        error({error = err, is_caelum_error = true})
    else
        if type(err) == "table" and getmetatable(err) and getmetatable(err).__class_table then
            error(err:what().."\n"..stack, 2)
        else
            error(tostring(err).."\n"..stack, 2)
        end
    end
end

-- Try-Catch-Finally block chain

local function find_handler(catches, error_obj)
    if not error_obj then return nil end

    if type(error_obj) == "string" then
        return nil
    end

    local error_mt = debug.getmetatable(error_obj)
    local error_type_name = error_mt.__class_table.__name
    
    local first_superclass_catch  = nil

    for _, catch in ipairs(catches) do
        if catch.exact_type and catch.exact_type == error_type_name then
            return catch
        end
        if catch.type and error_obj:instanceof(catch.type) then
            if not first_superclass_catch  then
                first_superclass_catch  = catch
            end
        end
    end

    if first_superclass_catch  then 
        return first_superclass_catch 
    end

    return nil
end

function try(try_func)
    local handler = {
        _error = nil,
        _catches = {},
        _finally = nil,
        _generic_catch = nil,
        _parent_handler = try_catch_stack[#try_catch_stack] or nil,
        _executed = false,
        _is_nested = #try_catch_stack > 0,
        _in_catch_block = false
    }

    table.insert(try_catch_stack, handler)

    local success, err = xpcall(try_func, debug.traceback)

    table.remove(try_catch_stack)

    if not success then
        if type(err) == "table" and err.is_caelum_error then
            handler._error = err.error
        else
            handler._error = Caelum.Error:new({msg = tostring(err), stack_trace_string = debug.traceback("", 2)})
        end
    end

    function handler:catch(error_type, fn)

        if type(error_type) == "function" and not fn then
            if self._generic_catch then
                error("Only one generic catch block allowed")
            end
            self._generic_catch = { fn = error_type }
            return self
        end

        if type(error_type) ~= "table" or not error_type.__type_name then
            error("Catch type must be a Caelum class")
        end

        if not Caelum.issubclass(error_type, Caelum.Error) then
            error("Error type must be of type Caelum.Error or a derived class")
        end

        table.insert(self._catches, {
            type = error_type,
            fn = fn,
            exact_type = error_type.__type_name
        })

        return self
    end

    function handler:finally(fn)
        self._finally = fn
        if not handler._executed then
            handler:_execute()
        end
        return self
    end

    function handler:close()
        if not handler._executed then
            handler:_execute()
        end
        return self
    end

    function handler:_execute()

        if self._executed then return end
        self._executed = true

        if self._error then
            local catch = find_handler(self._catches, self._error) or
                         self._generic_catch
            if catch then

                self._in_catch_block = true
                local success, catch_err = pcall(function()
                    catch.fn(self._error)
                end)
                self._in_catch_block = false

                if not success then
                    if self._parent_handler and not self._parent_handler._executed then
                        self._parent_handler._error = Caelum.Error:new({msg = tostring(catch_err), stack_trace_string = debug.traceback("", 2)})
                        self._parent_handler:_execute()
                    else
                        error({error = Caelum.Error:new({msg = tostring(catch_err), stack_trace_string = debug.traceback("", 2)}), 
                            is_caelum_error = true})
                    end
                end

            else
                if self._is_nested and self._parent_handler and not self._in_catch_block then
                    error({error = self._error, is_caelum_error = true})
                else
                    
                    if type(self._error) == "table" and getmetatable(self._error) and getmetatable(self._error).__class_table then
                        error(self._error:what().."\n"..self._error:stack_trace(), 2)
                    else
                        error(tostring(self._error).."\n"..self._error:stack_trace(), 2)
                    end
                end
            end
        end
        if self._finally then
            local success, finally_err = pcall(self._finally)
            if not success and self._parent_handler and not self._parent_handler._executed then
                self._parent_handler._error = Caelum.Error:new({msg = tostring(finally_err), stack_trace_string = debug.traceback("", 2)})
                self._parent_handler:_execute()
            end
        end
    end

    return handler
end

return Caelum
end)()

V['mimetypes.generated'] = (function(require)
-- This file is auto-generated from https://svn.apache.org/repos/asf/httpd/httpd/trunk/docs/conf/mime.types
-- DO NOT EDIT THIS FILE DIRECTLY
return {
  ["ez"]            = "application/andrew-inset",
  ["aw"]            = "application/applixware",
  ["atom"]          = "application/atom+xml",
  ["atomcat"]       = "application/atomcat+xml",
  ["atomsvc"]       = "application/atomsvc+xml",
  ["ccxml"]         = "application/ccxml+xml",
  ["cdmia"]         = "application/cdmi-capability",
  ["cdmic"]         = "application/cdmi-container",
  ["cdmid"]         = "application/cdmi-domain",
  ["cdmio"]         = "application/cdmi-object",
  ["cdmiq"]         = "application/cdmi-queue",
  ["cu"]            = "application/cu-seeme",
  ["davmount"]      = "application/davmount+xml",
  ["dbk"]           = "application/docbook+xml",
  ["dssc"]          = "application/dssc+der",
  ["xdssc"]         = "application/dssc+xml",
  ["ecma"]          = "application/ecmascript",
  ["emma"]          = "application/emma+xml",
  ["epub"]          = "application/epub+zip",
  ["exi"]           = "application/exi",
  ["pfr"]           = "application/font-tdpfr",
  ["gml"]           = "application/gml+xml",
  ["gpx"]           = "application/gpx+xml",
  ["gxf"]           = "application/gxf",
  ["stk"]           = "application/hyperstudio",
  ["ink"]           = "application/inkml+xml",
  ["inkml"]         = "application/inkml+xml",
  ["ipfix"]         = "application/ipfix",
  ["jar"]           = "application/java-archive",
  ["ser"]           = "application/java-serialized-object",
  ["class"]         = "application/java-vm",
  ["json"]          = "application/json",
  ["jsonml"]        = "application/jsonml+json",
  ["lostxml"]       = "application/lost+xml",
  ["hqx"]           = "application/mac-binhex40",
  ["cpt"]           = "application/mac-compactpro",
  ["mads"]          = "application/mads+xml",
  ["mrc"]           = "application/marc",
  ["mrcx"]          = "application/marcxml+xml",
  ["ma"]            = "application/mathematica",
  ["mb"]            = "application/mathematica",
  ["nb"]            = "application/mathematica",
  ["mathml"]        = "application/mathml+xml",
  ["mbox"]          = "application/mbox",
  ["mscml"]         = "application/mediaservercontrol+xml",
  ["metalink"]      = "application/metalink+xml",
  ["meta4"]         = "application/metalink4+xml",
  ["mets"]          = "application/mets+xml",
  ["mods"]          = "application/mods+xml",
  ["m21"]           = "application/mp21",
  ["mp21"]          = "application/mp21",
  ["mp4s"]          = "application/mp4",
  ["doc"]           = "application/msword",
  ["dot"]           = "application/msword",
  ["mxf"]           = "application/mxf",
  ["bin"]           = "application/octet-stream",
  ["bpk"]           = "application/octet-stream",
  ["deploy"]        = "application/octet-stream",
  ["dist"]          = "application/octet-stream",
  ["distz"]         = "application/octet-stream",
  ["dms"]           = "application/octet-stream",
  ["dump"]          = "application/octet-stream",
  ["elc"]           = "application/octet-stream",
  ["lrf"]           = "application/octet-stream",
  ["mar"]           = "application/octet-stream",
  ["pkg"]           = "application/octet-stream",
  ["so"]            = "application/octet-stream",
  ["oda"]           = "application/oda",
  ["opf"]           = "application/oebps-package+xml",
  ["ogx"]           = "application/ogg",
  ["omdoc"]         = "application/omdoc+xml",
  ["onepkg"]        = "application/onenote",
  ["onetmp"]        = "application/onenote",
  ["onetoc"]        = "application/onenote",
  ["onetoc2"]       = "application/onenote",
  ["oxps"]          = "application/oxps",
  ["xer"]           = "application/patch-ops-error+xml",
  ["pdf"]           = "application/pdf",
  ["pgp"]           = "application/pgp-encrypted",
  ["asc"]           = "application/pgp-signature",
  ["sig"]           = "application/pgp-signature",
  ["prf"]           = "application/pics-rules",
  ["p10"]           = "application/pkcs10",
  ["p7c"]           = "application/pkcs7-mime",
  ["p7m"]           = "application/pkcs7-mime",
  ["p7s"]           = "application/pkcs7-signature",
  ["p8"]            = "application/pkcs8",
  ["ac"]            = "application/pkix-attr-cert",
  ["cer"]           = "application/pkix-cert",
  ["crl"]           = "application/pkix-crl",
  ["pkipath"]       = "application/pkix-pkipath",
  ["pki"]           = "application/pkixcmp",
  ["pls"]           = "application/pls+xml",
  ["ai"]            = "application/postscript",
  ["eps"]           = "application/postscript",
  ["ps"]            = "application/postscript",
  ["cww"]           = "application/prs.cww",
  ["pskcxml"]       = "application/pskc+xml",
  ["rdf"]           = "application/rdf+xml",
  ["rif"]           = "application/reginfo+xml",
  ["rnc"]           = "application/relax-ng-compact-syntax",
  ["rl"]            = "application/resource-lists+xml",
  ["rld"]           = "application/resource-lists-diff+xml",
  ["rs"]            = "application/rls-services+xml",
  ["gbr"]           = "application/rpki-ghostbusters",
  ["mft"]           = "application/rpki-manifest",
  ["roa"]           = "application/rpki-roa",
  ["rsd"]           = "application/rsd+xml",
  ["rss"]           = "application/rss+xml",
  ["rtf"]           = "application/rtf",
  ["sbml"]          = "application/sbml+xml",
  ["scq"]           = "application/scvp-cv-request",
  ["scs"]           = "application/scvp-cv-response",
  ["spq"]           = "application/scvp-vp-request",
  ["spp"]           = "application/scvp-vp-response",
  ["sdp"]           = "application/sdp",
  ["setpay"]        = "application/set-payment-initiation",
  ["setreg"]        = "application/set-registration-initiation",
  ["shf"]           = "application/shf+xml",
  ["smi"]           = "application/smil+xml",
  ["smil"]          = "application/smil+xml",
  ["rq"]            = "application/sparql-query",
  ["srx"]           = "application/sparql-results+xml",
  ["gram"]          = "application/srgs",
  ["grxml"]         = "application/srgs+xml",
  ["sru"]           = "application/sru+xml",
  ["ssdl"]          = "application/ssdl+xml",
  ["ssml"]          = "application/ssml+xml",
  ["tei"]           = "application/tei+xml",
  ["teicorpus"]     = "application/tei+xml",
  ["tfi"]           = "application/thraud+xml",
  ["tsd"]           = "application/timestamped-data",
  ["plb"]           = "application/vnd.3gpp.pic-bw-large",
  ["psb"]           = "application/vnd.3gpp.pic-bw-small",
  ["pvb"]           = "application/vnd.3gpp.pic-bw-var",
  ["tcap"]          = "application/vnd.3gpp2.tcap",
  ["pwn"]           = "application/vnd.3m.post-it-notes",
  ["aso"]           = "application/vnd.accpac.simply.aso",
  ["imp"]           = "application/vnd.accpac.simply.imp",
  ["acu"]           = "application/vnd.acucobol",
  ["acutc"]         = "application/vnd.acucorp",
  ["atc"]           = "application/vnd.acucorp",
  ["air"]           = "application/vnd.adobe.air-application-installer-package+zip",
  ["fcdt"]          = "application/vnd.adobe.formscentral.fcdt",
  ["fxp"]           = "application/vnd.adobe.fxp",
  ["fxpl"]          = "application/vnd.adobe.fxp",
  ["xdp"]           = "application/vnd.adobe.xdp+xml",
  ["xfdf"]          = "application/vnd.adobe.xfdf",
  ["ahead"]         = "application/vnd.ahead.space",
  ["azf"]           = "application/vnd.airzip.filesecure.azf",
  ["azs"]           = "application/vnd.airzip.filesecure.azs",
  ["azw"]           = "application/vnd.amazon.ebook",
  ["acc"]           = "application/vnd.americandynamics.acc",
  ["ami"]           = "application/vnd.amiga.ami",
  ["apk"]           = "application/vnd.android.package-archive",
  ["cii"]           = "application/vnd.anser-web-certificate-issue-initiation",
  ["fti"]           = "application/vnd.anser-web-funds-transfer-initiation",
  ["atx"]           = "application/vnd.antix.game-component",
  ["mpkg"]          = "application/vnd.apple.installer+xml",
  ["m3u8"]          = "application/vnd.apple.mpegurl",
  ["swi"]           = "application/vnd.aristanetworks.swi",
  ["iota"]          = "application/vnd.astraea-software.iota",
  ["aep"]           = "application/vnd.audiograph",
  ["mpm"]           = "application/vnd.blueice.multipass",
  ["bmi"]           = "application/vnd.bmi",
  ["rep"]           = "application/vnd.businessobjects",
  ["cdxml"]         = "application/vnd.chemdraw+xml",
  ["mmd"]           = "application/vnd.chipnuts.karaoke-mmd",
  ["cdy"]           = "application/vnd.cinderella",
  ["cla"]           = "application/vnd.claymore",
  ["rp9"]           = "application/vnd.cloanto.rp9",
  ["c4d"]           = "application/vnd.clonk.c4group",
  ["c4f"]           = "application/vnd.clonk.c4group",
  ["c4g"]           = "application/vnd.clonk.c4group",
  ["c4p"]           = "application/vnd.clonk.c4group",
  ["c4u"]           = "application/vnd.clonk.c4group",
  ["c11amc"]        = "application/vnd.cluetrust.cartomobile-config",
  ["c11amz"]        = "application/vnd.cluetrust.cartomobile-config-pkg",
  ["csp"]           = "application/vnd.commonspace",
  ["cdbcmsg"]       = "application/vnd.contact.cmsg",
  ["cmc"]           = "application/vnd.cosmocaller",
  ["clkx"]          = "application/vnd.crick.clicker",
  ["clkk"]          = "application/vnd.crick.clicker.keyboard",
  ["clkp"]          = "application/vnd.crick.clicker.palette",
  ["clkt"]          = "application/vnd.crick.clicker.template",
  ["clkw"]          = "application/vnd.crick.clicker.wordbank",
  ["wbs"]           = "application/vnd.criticaltools.wbs+xml",
  ["pml"]           = "application/vnd.ctc-posml",
  ["ppd"]           = "application/vnd.cups-ppd",
  ["car"]           = "application/vnd.curl.car",
  ["pcurl"]         = "application/vnd.curl.pcurl",
  ["dart"]          = "application/vnd.dart",
  ["rdz"]           = "application/vnd.data-vision.rdz",
  ["uvd"]           = "application/vnd.dece.data",
  ["uvf"]           = "application/vnd.dece.data",
  ["uvvd"]          = "application/vnd.dece.data",
  ["uvvf"]          = "application/vnd.dece.data",
  ["uvt"]           = "application/vnd.dece.ttml+xml",
  ["uvvt"]          = "application/vnd.dece.ttml+xml",
  ["uvvx"]          = "application/vnd.dece.unspecified",
  ["uvx"]           = "application/vnd.dece.unspecified",
  ["uvvz"]          = "application/vnd.dece.zip",
  ["uvz"]           = "application/vnd.dece.zip",
  ["fe_launch"]     = "application/vnd.denovo.fcselayout-link",
  ["dna"]           = "application/vnd.dna",
  ["mlp"]           = "application/vnd.dolby.mlp",
  ["dpg"]           = "application/vnd.dpgraph",
  ["dfac"]          = "application/vnd.dreamfactory",
  ["kpxx"]          = "application/vnd.ds-keypoint",
  ["ait"]           = "application/vnd.dvb.ait",
  ["svc"]           = "application/vnd.dvb.service",
  ["geo"]           = "application/vnd.dynageo",
  ["mag"]           = "application/vnd.ecowin.chart",
  ["nml"]           = "application/vnd.enliven",
  ["esf"]           = "application/vnd.epson.esf",
  ["msf"]           = "application/vnd.epson.msf",
  ["qam"]           = "application/vnd.epson.quickanime",
  ["slt"]           = "application/vnd.epson.salt",
  ["ssf"]           = "application/vnd.epson.ssf",
  ["es3"]           = "application/vnd.eszigno3+xml",
  ["et3"]           = "application/vnd.eszigno3+xml",
  ["ez2"]           = "application/vnd.ezpix-album",
  ["ez3"]           = "application/vnd.ezpix-package",
  ["fdf"]           = "application/vnd.fdf",
  ["mseed"]         = "application/vnd.fdsn.mseed",
  ["dataless"]      = "application/vnd.fdsn.seed",
  ["seed"]          = "application/vnd.fdsn.seed",
  ["gph"]           = "application/vnd.flographit",
  ["ftc"]           = "application/vnd.fluxtime.clip",
  ["book"]          = "application/vnd.framemaker",
  ["fm"]            = "application/vnd.framemaker",
  ["frame"]         = "application/vnd.framemaker",
  ["maker"]         = "application/vnd.framemaker",
  ["fnc"]           = "application/vnd.frogans.fnc",
  ["ltf"]           = "application/vnd.frogans.ltf",
  ["fsc"]           = "application/vnd.fsc.weblaunch",
  ["oas"]           = "application/vnd.fujitsu.oasys",
  ["oa2"]           = "application/vnd.fujitsu.oasys2",
  ["oa3"]           = "application/vnd.fujitsu.oasys3",
  ["fg5"]           = "application/vnd.fujitsu.oasysgp",
  ["bh2"]           = "application/vnd.fujitsu.oasysprs",
  ["ddd"]           = "application/vnd.fujixerox.ddd",
  ["xdw"]           = "application/vnd.fujixerox.docuworks",
  ["xbd"]           = "application/vnd.fujixerox.docuworks.binder",
  ["fzs"]           = "application/vnd.fuzzysheet",
  ["txd"]           = "application/vnd.genomatix.tuxedo",
  ["ggb"]           = "application/vnd.geogebra.file",
  ["ggs"]           = "application/vnd.geogebra.slides",
  ["ggt"]           = "application/vnd.geogebra.tool",
  ["gex"]           = "application/vnd.geometry-explorer",
  ["gre"]           = "application/vnd.geometry-explorer",
  ["gxt"]           = "application/vnd.geonext",
  ["g2w"]           = "application/vnd.geoplan",
  ["g3w"]           = "application/vnd.geospace",
  ["gmx"]           = "application/vnd.gmx",
  ["kml"]           = "application/vnd.google-earth.kml+xml",
  ["kmz"]           = "application/vnd.google-earth.kmz",
  ["gqf"]           = "application/vnd.grafeq",
  ["gqs"]           = "application/vnd.grafeq",
  ["gac"]           = "application/vnd.groove-account",
  ["ghf"]           = "application/vnd.groove-help",
  ["gim"]           = "application/vnd.groove-identity-message",
  ["grv"]           = "application/vnd.groove-injector",
  ["gtm"]           = "application/vnd.groove-tool-message",
  ["tpl"]           = "application/vnd.groove-tool-template",
  ["vcg"]           = "application/vnd.groove-vcard",
  ["hal"]           = "application/vnd.hal+xml",
  ["zmm"]           = "application/vnd.handheld-entertainment+xml",
  ["hbci"]          = "application/vnd.hbci",
  ["les"]           = "application/vnd.hhe.lesson-player",
  ["hpgl"]          = "application/vnd.hp-hpgl",
  ["hpid"]          = "application/vnd.hp-hpid",
  ["hps"]           = "application/vnd.hp-hps",
  ["jlt"]           = "application/vnd.hp-jlyt",
  ["pcl"]           = "application/vnd.hp-pcl",
  ["pclxl"]         = "application/vnd.hp-pclxl",
  ["sfd-hdstx"]     = "application/vnd.hydrostatix.sof-data",
  ["mpy"]           = "application/vnd.ibm.minipay",
  ["afp"]           = "application/vnd.ibm.modcap",
  ["list3820"]      = "application/vnd.ibm.modcap",
  ["listafp"]       = "application/vnd.ibm.modcap",
  ["irm"]           = "application/vnd.ibm.rights-management",
  ["sc"]            = "application/vnd.ibm.secure-container",
  ["icc"]           = "application/vnd.iccprofile",
  ["icm"]           = "application/vnd.iccprofile",
  ["igl"]           = "application/vnd.igloader",
  ["ivp"]           = "application/vnd.immervision-ivp",
  ["ivu"]           = "application/vnd.immervision-ivu",
  ["igm"]           = "application/vnd.insors.igm",
  ["xpw"]           = "application/vnd.intercon.formnet",
  ["xpx"]           = "application/vnd.intercon.formnet",
  ["i2g"]           = "application/vnd.intergeo",
  ["qbo"]           = "application/vnd.intu.qbo",
  ["qfx"]           = "application/vnd.intu.qfx",
  ["rcprofile"]     = "application/vnd.ipunplugged.rcprofile",
  ["irp"]           = "application/vnd.irepository.package+xml",
  ["xpr"]           = "application/vnd.is-xpr",
  ["fcs"]           = "application/vnd.isac.fcs",
  ["jam"]           = "application/vnd.jam",
  ["rms"]           = "application/vnd.jcp.javame.midlet-rms",
  ["jisp"]          = "application/vnd.jisp",
  ["joda"]          = "application/vnd.joost.joda-archive",
  ["ktr"]           = "application/vnd.kahootz",
  ["ktz"]           = "application/vnd.kahootz",
  ["karbon"]        = "application/vnd.kde.karbon",
  ["chrt"]          = "application/vnd.kde.kchart",
  ["kfo"]           = "application/vnd.kde.kformula",
  ["flw"]           = "application/vnd.kde.kivio",
  ["kon"]           = "application/vnd.kde.kontour",
  ["kpr"]           = "application/vnd.kde.kpresenter",
  ["kpt"]           = "application/vnd.kde.kpresenter",
  ["ksp"]           = "application/vnd.kde.kspread",
  ["kwd"]           = "application/vnd.kde.kword",
  ["kwt"]           = "application/vnd.kde.kword",
  ["htke"]          = "application/vnd.kenameaapp",
  ["kia"]           = "application/vnd.kidspiration",
  ["kne"]           = "application/vnd.kinar",
  ["knp"]           = "application/vnd.kinar",
  ["skd"]           = "application/vnd.koan",
  ["skm"]           = "application/vnd.koan",
  ["skp"]           = "application/vnd.koan",
  ["skt"]           = "application/vnd.koan",
  ["sse"]           = "application/vnd.kodak-descriptor",
  ["lasxml"]        = "application/vnd.las.las+xml",
  ["lbd"]           = "application/vnd.llamagraphics.life-balance.desktop",
  ["lbe"]           = "application/vnd.llamagraphics.life-balance.exchange+xml",
  ["123"]           = "application/vnd.lotus-1-2-3",
  ["apr"]           = "application/vnd.lotus-approach",
  ["pre"]           = "application/vnd.lotus-freelance",
  ["nsf"]           = "application/vnd.lotus-notes",
  ["org"]           = "application/vnd.lotus-organizer",
  ["scm"]           = "application/vnd.lotus-screencam",
  ["lwp"]           = "application/vnd.lotus-wordpro",
  ["portpkg"]       = "application/vnd.macports.portpkg",
  ["mcd"]           = "application/vnd.mcd",
  ["mc1"]           = "application/vnd.medcalcdata",
  ["cdkey"]         = "application/vnd.mediastation.cdkey",
  ["mwf"]           = "application/vnd.mfer",
  ["mfm"]           = "application/vnd.mfmp",
  ["flo"]           = "application/vnd.micrografx.flo",
  ["igx"]           = "application/vnd.micrografx.igx",
  ["mif"]           = "application/vnd.mif",
  ["daf"]           = "application/vnd.mobius.daf",
  ["dis"]           = "application/vnd.mobius.dis",
  ["mbk"]           = "application/vnd.mobius.mbk",
  ["mqy"]           = "application/vnd.mobius.mqy",
  ["msl"]           = "application/vnd.mobius.msl",
  ["plc"]           = "application/vnd.mobius.plc",
  ["txf"]           = "application/vnd.mobius.txf",
  ["mpn"]           = "application/vnd.mophun.application",
  ["mpc"]           = "application/vnd.mophun.certificate",
  ["xul"]           = "application/vnd.mozilla.xul+xml",
  ["cil"]           = "application/vnd.ms-artgalry",
  ["cab"]           = "application/vnd.ms-cab-compressed",
  ["xla"]           = "application/vnd.ms-excel",
  ["xlc"]           = "application/vnd.ms-excel",
  ["xlm"]           = "application/vnd.ms-excel",
  ["xls"]           = "application/vnd.ms-excel",
  ["xlt"]           = "application/vnd.ms-excel",
  ["xlw"]           = "application/vnd.ms-excel",
  ["xlam"]          = "application/vnd.ms-excel.addin.macroenabled.12",
  ["xlsb"]          = "application/vnd.ms-excel.sheet.binary.macroenabled.12",
  ["xlsm"]          = "application/vnd.ms-excel.sheet.macroenabled.12",
  ["xltm"]          = "application/vnd.ms-excel.template.macroenabled.12",
  ["eot"]           = "application/vnd.ms-fontobject",
  ["chm"]           = "application/vnd.ms-htmlhelp",
  ["ims"]           = "application/vnd.ms-ims",
  ["lrm"]           = "application/vnd.ms-lrm",
  ["thmx"]          = "application/vnd.ms-officetheme",
  ["cat"]           = "application/vnd.ms-pki.seccat",
  ["stl"]           = "application/vnd.ms-pki.stl",
  ["pot"]           = "application/vnd.ms-powerpoint",
  ["pps"]           = "application/vnd.ms-powerpoint",
  ["ppt"]           = "application/vnd.ms-powerpoint",
  ["ppam"]          = "application/vnd.ms-powerpoint.addin.macroenabled.12",
  ["pptm"]          = "application/vnd.ms-powerpoint.presentation.macroenabled.12",
  ["sldm"]          = "application/vnd.ms-powerpoint.slide.macroenabled.12",
  ["ppsm"]          = "application/vnd.ms-powerpoint.slideshow.macroenabled.12",
  ["potm"]          = "application/vnd.ms-powerpoint.template.macroenabled.12",
  ["mpp"]           = "application/vnd.ms-project",
  ["mpt"]           = "application/vnd.ms-project",
  ["docm"]          = "application/vnd.ms-word.document.macroenabled.12",
  ["dotm"]          = "application/vnd.ms-word.template.macroenabled.12",
  ["wcm"]           = "application/vnd.ms-works",
  ["wdb"]           = "application/vnd.ms-works",
  ["wks"]           = "application/vnd.ms-works",
  ["wps"]           = "application/vnd.ms-works",
  ["wpl"]           = "application/vnd.ms-wpl",
  ["xps"]           = "application/vnd.ms-xpsdocument",
  ["mseq"]          = "application/vnd.mseq",
  ["mus"]           = "application/vnd.musician",
  ["msty"]          = "application/vnd.muvee.style",
  ["taglet"]        = "application/vnd.mynfc",
  ["nlu"]           = "application/vnd.neurolanguage.nlu",
  ["nitf"]          = "application/vnd.nitf",
  ["ntf"]           = "application/vnd.nitf",
  ["nnd"]           = "application/vnd.noblenet-directory",
  ["nns"]           = "application/vnd.noblenet-sealer",
  ["nnw"]           = "application/vnd.noblenet-web",
  ["ngdat"]         = "application/vnd.nokia.n-gage.data",
  ["n-gage"]        = "application/vnd.nokia.n-gage.symbian.install",
  ["rpst"]          = "application/vnd.nokia.radio-preset",
  ["rpss"]          = "application/vnd.nokia.radio-presets",
  ["edm"]           = "application/vnd.novadigm.edm",
  ["edx"]           = "application/vnd.novadigm.edx",
  ["ext"]           = "application/vnd.novadigm.ext",
  ["odc"]           = "application/vnd.oasis.opendocument.chart",
  ["otc"]           = "application/vnd.oasis.opendocument.chart-template",
  ["odb"]           = "application/vnd.oasis.opendocument.database",
  ["odf"]           = "application/vnd.oasis.opendocument.formula",
  ["odft"]          = "application/vnd.oasis.opendocument.formula-template",
  ["odg"]           = "application/vnd.oasis.opendocument.graphics",
  ["otg"]           = "application/vnd.oasis.opendocument.graphics-template",
  ["odi"]           = "application/vnd.oasis.opendocument.image",
  ["oti"]           = "application/vnd.oasis.opendocument.image-template",
  ["odp"]           = "application/vnd.oasis.opendocument.presentation",
  ["otp"]           = "application/vnd.oasis.opendocument.presentation-template",
  ["ods"]           = "application/vnd.oasis.opendocument.spreadsheet",
  ["ots"]           = "application/vnd.oasis.opendocument.spreadsheet-template",
  ["odt"]           = "application/vnd.oasis.opendocument.text",
  ["odm"]           = "application/vnd.oasis.opendocument.text-master",
  ["ott"]           = "application/vnd.oasis.opendocument.text-template",
  ["oth"]           = "application/vnd.oasis.opendocument.text-web",
  ["xo"]            = "application/vnd.olpc-sugar",
  ["dd2"]           = "application/vnd.oma.dd2+xml",
  ["oxt"]           = "application/vnd.openofficeorg.extension",
  ["pptx"]          = "application/vnd.openxmlformats-officedocument.presentationml.presentation",
  ["sldx"]          = "application/vnd.openxmlformats-officedocument.presentationml.slide",
  ["ppsx"]          = "application/vnd.openxmlformats-officedocument.presentationml.slideshow",
  ["potx"]          = "application/vnd.openxmlformats-officedocument.presentationml.template",
  ["xlsx"]          = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  ["xltx"]          = "application/vnd.openxmlformats-officedocument.spreadsheetml.template",
  ["docx"]          = "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
  ["dotx"]          = "application/vnd.openxmlformats-officedocument.wordprocessingml.template",
  ["mgp"]           = "application/vnd.osgeo.mapguide.package",
  ["dp"]            = "application/vnd.osgi.dp",
  ["esa"]           = "application/vnd.osgi.subsystem",
  ["oprc"]          = "application/vnd.palm",
  ["pdb"]           = "application/vnd.palm",
  ["pqa"]           = "application/vnd.palm",
  ["paw"]           = "application/vnd.pawaafile",
  ["str"]           = "application/vnd.pg.format",
  ["ei6"]           = "application/vnd.pg.osasli",
  ["efif"]          = "application/vnd.picsel",
  ["wg"]            = "application/vnd.pmi.widget",
  ["plf"]           = "application/vnd.pocketlearn",
  ["pbd"]           = "application/vnd.powerbuilder6",
  ["box"]           = "application/vnd.previewsystems.box",
  ["mgz"]           = "application/vnd.proteus.magazine",
  ["qps"]           = "application/vnd.publishare-delta-tree",
  ["ptid"]          = "application/vnd.pvi.ptid1",
  ["qwd"]           = "application/vnd.quark.quarkxpress",
  ["qwt"]           = "application/vnd.quark.quarkxpress",
  ["qxb"]           = "application/vnd.quark.quarkxpress",
  ["qxd"]           = "application/vnd.quark.quarkxpress",
  ["qxl"]           = "application/vnd.quark.quarkxpress",
  ["qxt"]           = "application/vnd.quark.quarkxpress",
  ["bed"]           = "application/vnd.realvnc.bed",
  ["mxl"]           = "application/vnd.recordare.musicxml",
  ["musicxml"]      = "application/vnd.recordare.musicxml+xml",
  ["cryptonote"]    = "application/vnd.rig.cryptonote",
  ["cod"]           = "application/vnd.rim.cod",
  ["rm"]            = "application/vnd.rn-realmedia",
  ["rmvb"]          = "application/vnd.rn-realmedia-vbr",
  ["link66"]        = "application/vnd.route66.link66+xml",
  ["st"]            = "application/vnd.sailingtracker.track",
  ["see"]           = "application/vnd.seemail",
  ["sema"]          = "application/vnd.sema",
  ["semd"]          = "application/vnd.semd",
  ["semf"]          = "application/vnd.semf",
  ["ifm"]           = "application/vnd.shana.informed.formdata",
  ["itp"]           = "application/vnd.shana.informed.formtemplate",
  ["iif"]           = "application/vnd.shana.informed.interchange",
  ["ipk"]           = "application/vnd.shana.informed.package",
  ["twd"]           = "application/vnd.simtech-mindmapper",
  ["twds"]          = "application/vnd.simtech-mindmapper",
  ["mmf"]           = "application/vnd.smaf",
  ["teacher"]       = "application/vnd.smart.teacher",
  ["sdkd"]          = "application/vnd.solent.sdkm+xml",
  ["sdkm"]          = "application/vnd.solent.sdkm+xml",
  ["dxp"]           = "application/vnd.spotfire.dxp",
  ["sfs"]           = "application/vnd.spotfire.sfs",
  ["sdc"]           = "application/vnd.stardivision.calc",
  ["sda"]           = "application/vnd.stardivision.draw",
  ["sdd"]           = "application/vnd.stardivision.impress",
  ["smf"]           = "application/vnd.stardivision.math",
  ["sdw"]           = "application/vnd.stardivision.writer",
  ["vor"]           = "application/vnd.stardivision.writer",
  ["sgl"]           = "application/vnd.stardivision.writer-global",
  ["smzip"]         = "application/vnd.stepmania.package",
  ["sm"]            = "application/vnd.stepmania.stepchart",
  ["sxc"]           = "application/vnd.sun.xml.calc",
  ["stc"]           = "application/vnd.sun.xml.calc.template",
  ["sxd"]           = "application/vnd.sun.xml.draw",
  ["std"]           = "application/vnd.sun.xml.draw.template",
  ["sxi"]           = "application/vnd.sun.xml.impress",
  ["sti"]           = "application/vnd.sun.xml.impress.template",
  ["sxm"]           = "application/vnd.sun.xml.math",
  ["sxw"]           = "application/vnd.sun.xml.writer",
  ["sxg"]           = "application/vnd.sun.xml.writer.global",
  ["stw"]           = "application/vnd.sun.xml.writer.template",
  ["sus"]           = "application/vnd.sus-calendar",
  ["susp"]          = "application/vnd.sus-calendar",
  ["svd"]           = "application/vnd.svd",
  ["sis"]           = "application/vnd.symbian.install",
  ["sisx"]          = "application/vnd.symbian.install",
  ["xsm"]           = "application/vnd.syncml+xml",
  ["bdm"]           = "application/vnd.syncml.dm+wbxml",
  ["xdm"]           = "application/vnd.syncml.dm+xml",
  ["tao"]           = "application/vnd.tao.intent-module-archive",
  ["cap"]           = "application/vnd.tcpdump.pcap",
  ["dmp"]           = "application/vnd.tcpdump.pcap",
  ["pcap"]          = "application/vnd.tcpdump.pcap",
  ["tmo"]           = "application/vnd.tmobile-livetv",
  ["tpt"]           = "application/vnd.trid.tpt",
  ["mxs"]           = "application/vnd.triscape.mxs",
  ["tra"]           = "application/vnd.trueapp",
  ["ufd"]           = "application/vnd.ufdl",
  ["ufdl"]          = "application/vnd.ufdl",
  ["utz"]           = "application/vnd.uiq.theme",
  ["umj"]           = "application/vnd.umajin",
  ["unityweb"]      = "application/vnd.unity",
  ["uoml"]          = "application/vnd.uoml+xml",
  ["vcx"]           = "application/vnd.vcx",
  ["vsd"]           = "application/vnd.visio",
  ["vss"]           = "application/vnd.visio",
  ["vst"]           = "application/vnd.visio",
  ["vsw"]           = "application/vnd.visio",
  ["vis"]           = "application/vnd.visionary",
  ["vsf"]           = "application/vnd.vsf",
  ["wbxml"]         = "application/vnd.wap.wbxml",
  ["wmlc"]          = "application/vnd.wap.wmlc",
  ["wmlsc"]         = "application/vnd.wap.wmlscriptc",
  ["wtb"]           = "application/vnd.webturbo",
  ["nbp"]           = "application/vnd.wolfram.player",
  ["wpd"]           = "application/vnd.wordperfect",
  ["wqd"]           = "application/vnd.wqd",
  ["stf"]           = "application/vnd.wt.stf",
  ["xar"]           = "application/vnd.xara",
  ["xfdl"]          = "application/vnd.xfdl",
  ["hvd"]           = "application/vnd.yamaha.hv-dic",
  ["hvs"]           = "application/vnd.yamaha.hv-script",
  ["hvp"]           = "application/vnd.yamaha.hv-voice",
  ["osf"]           = "application/vnd.yamaha.openscoreformat",
  ["osfpvg"]        = "application/vnd.yamaha.openscoreformat.osfpvg+xml",
  ["saf"]           = "application/vnd.yamaha.smaf-audio",
  ["spf"]           = "application/vnd.yamaha.smaf-phrase",
  ["cmp"]           = "application/vnd.yellowriver-custom-menu",
  ["zir"]           = "application/vnd.zul",
  ["zirz"]          = "application/vnd.zul",
  ["zaz"]           = "application/vnd.zzazz.deck+xml",
  ["vxml"]          = "application/voicexml+xml",
  ["wasm"]          = "application/wasm",
  ["wgt"]           = "application/widget",
  ["hlp"]           = "application/winhlp",
  ["wsdl"]          = "application/wsdl+xml",
  ["wspolicy"]      = "application/wspolicy+xml",
  ["7z"]            = "application/x-7z-compressed",
  ["abw"]           = "application/x-abiword",
  ["ace"]           = "application/x-ace-compressed",
  ["dmg"]           = "application/x-apple-diskimage",
  ["aab"]           = "application/x-authorware-bin",
  ["u32"]           = "application/x-authorware-bin",
  ["vox"]           = "application/x-authorware-bin",
  ["x32"]           = "application/x-authorware-bin",
  ["aam"]           = "application/x-authorware-map",
  ["aas"]           = "application/x-authorware-seg",
  ["bcpio"]         = "application/x-bcpio",
  ["torrent"]       = "application/x-bittorrent",
  ["blb"]           = "application/x-blorb",
  ["blorb"]         = "application/x-blorb",
  ["bz"]            = "application/x-bzip",
  ["boz"]           = "application/x-bzip2",
  ["bz2"]           = "application/x-bzip2",
  ["cb7"]           = "application/x-cbr",
  ["cba"]           = "application/x-cbr",
  ["cbr"]           = "application/x-cbr",
  ["cbt"]           = "application/x-cbr",
  ["cbz"]           = "application/x-cbr",
  ["vcd"]           = "application/x-cdlink",
  ["cfs"]           = "application/x-cfs-compressed",
  ["chat"]          = "application/x-chat",
  ["pgn"]           = "application/x-chess-pgn",
  ["nsc"]           = "application/x-conference",
  ["cpio"]          = "application/x-cpio",
  ["csh"]           = "application/x-csh",
  ["deb"]           = "application/x-debian-package",
  ["udeb"]          = "application/x-debian-package",
  ["dgc"]           = "application/x-dgc-compressed",
  ["cct"]           = "application/x-director",
  ["cst"]           = "application/x-director",
  ["cxt"]           = "application/x-director",
  ["dcr"]           = "application/x-director",
  ["dir"]           = "application/x-director",
  ["dxr"]           = "application/x-director",
  ["fgd"]           = "application/x-director",
  ["swa"]           = "application/x-director",
  ["w3d"]           = "application/x-director",
  ["wad"]           = "application/x-doom",
  ["ncx"]           = "application/x-dtbncx+xml",
  ["dtb"]           = "application/x-dtbook+xml",
  ["res"]           = "application/x-dtbresource+xml",
  ["dvi"]           = "application/x-dvi",
  ["evy"]           = "application/x-envoy",
  ["eva"]           = "application/x-eva",
  ["bdf"]           = "application/x-font-bdf",
  ["gsf"]           = "application/x-font-ghostscript",
  ["psf"]           = "application/x-font-linux-psf",
  ["pcf"]           = "application/x-font-pcf",
  ["snf"]           = "application/x-font-snf",
  ["afm"]           = "application/x-font-type1",
  ["pfa"]           = "application/x-font-type1",
  ["pfb"]           = "application/x-font-type1",
  ["pfm"]           = "application/x-font-type1",
  ["arc"]           = "application/x-freearc",
  ["spl"]           = "application/x-futuresplash",
  ["gca"]           = "application/x-gca-compressed",
  ["ulx"]           = "application/x-glulx",
  ["gnumeric"]      = "application/x-gnumeric",
  ["gramps"]        = "application/x-gramps-xml",
  ["gtar"]          = "application/x-gtar",
  ["hdf"]           = "application/x-hdf",
  ["install"]       = "application/x-install-instructions",
  ["iso"]           = "application/x-iso9660-image",
  ["jnlp"]          = "application/x-java-jnlp-file",
  ["latex"]         = "application/x-latex",
  ["lha"]           = "application/x-lzh-compressed",
  ["lzh"]           = "application/x-lzh-compressed",
  ["mie"]           = "application/x-mie",
  ["mobi"]          = "application/x-mobipocket-ebook",
  ["prc"]           = "application/x-mobipocket-ebook",
  ["application"]   = "application/x-ms-application",
  ["lnk"]           = "application/x-ms-shortcut",
  ["wmd"]           = "application/x-ms-wmd",
--["wmz"]           = "application/x-ms-wmz", -- duplicate extension
  ["xbap"]          = "application/x-ms-xbap",
  ["mdb"]           = "application/x-msaccess",
  ["obd"]           = "application/x-msbinder",
  ["crd"]           = "application/x-mscardfile",
  ["clp"]           = "application/x-msclip",
  ["bat"]           = "application/x-msdownload",
  ["com"]           = "application/x-msdownload",
  ["dll"]           = "application/x-msdownload",
  ["exe"]           = "application/x-msdownload",
  ["msi"]           = "application/x-msdownload",
  ["m13"]           = "application/x-msmediaview",
  ["m14"]           = "application/x-msmediaview",
  ["mvb"]           = "application/x-msmediaview",
  ["emf"]           = "application/x-msmetafile",
  ["emz"]           = "application/x-msmetafile",
  ["wmf"]           = "application/x-msmetafile",
--["wmz"]           = "application/x-msmetafile", -- duplicate extension
  ["mny"]           = "application/x-msmoney",
  ["pub"]           = "application/x-mspublisher",
  ["scd"]           = "application/x-msschedule",
  ["trm"]           = "application/x-msterminal",
  ["wri"]           = "application/x-mswrite",
  ["cdf"]           = "application/x-netcdf",
  ["nc"]            = "application/x-netcdf",
  ["nzb"]           = "application/x-nzb",
  ["p12"]           = "application/x-pkcs12",
  ["pfx"]           = "application/x-pkcs12",
  ["p7b"]           = "application/x-pkcs7-certificates",
  ["spc"]           = "application/x-pkcs7-certificates",
  ["p7r"]           = "application/x-pkcs7-certreqresp",
  ["rar"]           = "application/x-rar-compressed",
  ["ris"]           = "application/x-research-info-systems",
  ["sh"]            = "application/x-sh",
  ["shar"]          = "application/x-shar",
  ["swf"]           = "application/x-shockwave-flash",
  ["xap"]           = "application/x-silverlight-app",
  ["sql"]           = "application/x-sql",
  ["sit"]           = "application/x-stuffit",
  ["sitx"]          = "application/x-stuffitx",
  ["srt"]           = "application/x-subrip",
  ["sv4cpio"]       = "application/x-sv4cpio",
  ["sv4crc"]        = "application/x-sv4crc",
  ["t3"]            = "application/x-t3vm-image",
  ["gam"]           = "application/x-tads",
  ["tar"]           = "application/x-tar",
  ["tcl"]           = "application/x-tcl",
  ["tex"]           = "application/x-tex",
  ["tfm"]           = "application/x-tex-tfm",
  ["texi"]          = "application/x-texinfo",
  ["texinfo"]       = "application/x-texinfo",
  ["obj"]           = "application/x-tgif",
  ["ustar"]         = "application/x-ustar",
  ["src"]           = "application/x-wais-source",
  ["crt"]           = "application/x-x509-ca-cert",
  ["der"]           = "application/x-x509-ca-cert",
  ["fig"]           = "application/x-xfig",
  ["xlf"]           = "application/x-xliff+xml",
  ["xpi"]           = "application/x-xpinstall",
  ["xz"]            = "application/x-xz",
  ["z1"]            = "application/x-zmachine",
  ["z2"]            = "application/x-zmachine",
  ["z3"]            = "application/x-zmachine",
  ["z4"]            = "application/x-zmachine",
  ["z5"]            = "application/x-zmachine",
  ["z6"]            = "application/x-zmachine",
  ["z7"]            = "application/x-zmachine",
  ["z8"]            = "application/x-zmachine",
  ["xaml"]          = "application/xaml+xml",
  ["xdf"]           = "application/xcap-diff+xml",
  ["xenc"]          = "application/xenc+xml",
  ["xht"]           = "application/xhtml+xml",
  ["xhtml"]         = "application/xhtml+xml",
  ["xml"]           = "application/xml",
  ["xsl"]           = "application/xml",
  ["dtd"]           = "application/xml-dtd",
  ["xop"]           = "application/xop+xml",
  ["xpl"]           = "application/xproc+xml",
  ["xslt"]          = "application/xslt+xml",
  ["xspf"]          = "application/xspf+xml",
  ["mxml"]          = "application/xv+xml",
  ["xhvml"]         = "application/xv+xml",
  ["xvm"]           = "application/xv+xml",
  ["xvml"]          = "application/xv+xml",
  ["yang"]          = "application/yang",
  ["yin"]           = "application/yin+xml",
  ["zip"]           = "application/zip",
  ["adp"]           = "audio/adpcm",
  ["au"]            = "audio/basic",
  ["snd"]           = "audio/basic",
  ["kar"]           = "audio/midi",
  ["mid"]           = "audio/midi",
  ["midi"]          = "audio/midi",
  ["rmi"]           = "audio/midi",
  ["m4a"]           = "audio/mp4",
  ["mp4a"]          = "audio/mp4",
  ["m2a"]           = "audio/mpeg",
  ["m3a"]           = "audio/mpeg",
  ["mp2"]           = "audio/mpeg",
  ["mp2a"]          = "audio/mpeg",
  ["mp3"]           = "audio/mpeg",
  ["mpga"]          = "audio/mpeg",
  ["oga"]           = "audio/ogg",
  ["ogg"]           = "audio/ogg",
  ["opus"]          = "audio/ogg",
  ["spx"]           = "audio/ogg",
  ["s3m"]           = "audio/s3m",
  ["sil"]           = "audio/silk",
  ["uva"]           = "audio/vnd.dece.audio",
  ["uvva"]          = "audio/vnd.dece.audio",
  ["eol"]           = "audio/vnd.digital-winds",
  ["dra"]           = "audio/vnd.dra",
  ["dts"]           = "audio/vnd.dts",
  ["dtshd"]         = "audio/vnd.dts.hd",
  ["lvp"]           = "audio/vnd.lucent.voice",
  ["pya"]           = "audio/vnd.ms-playready.media.pya",
  ["ecelp4800"]     = "audio/vnd.nuera.ecelp4800",
  ["ecelp7470"]     = "audio/vnd.nuera.ecelp7470",
  ["ecelp9600"]     = "audio/vnd.nuera.ecelp9600",
  ["rip"]           = "audio/vnd.rip",
  ["weba"]          = "audio/webm",
  ["aac"]           = "audio/x-aac",
  ["aif"]           = "audio/x-aiff",
  ["aifc"]          = "audio/x-aiff",
  ["aiff"]          = "audio/x-aiff",
  ["caf"]           = "audio/x-caf",
  ["flac"]          = "audio/x-flac",
  ["mka"]           = "audio/x-matroska",
  ["m3u"]           = "audio/x-mpegurl",
  ["wax"]           = "audio/x-ms-wax",
  ["wma"]           = "audio/x-ms-wma",
  ["ra"]            = "audio/x-pn-realaudio",
  ["ram"]           = "audio/x-pn-realaudio",
  ["rmp"]           = "audio/x-pn-realaudio-plugin",
  ["wav"]           = "audio/x-wav",
  ["xm"]            = "audio/xm",
  ["cdx"]           = "chemical/x-cdx",
  ["cif"]           = "chemical/x-cif",
  ["cmdf"]          = "chemical/x-cmdf",
  ["cml"]           = "chemical/x-cml",
  ["csml"]          = "chemical/x-csml",
  ["xyz"]           = "chemical/x-xyz",
  ["ttc"]           = "font/collection",
  ["otf"]           = "font/otf",
  ["ttf"]           = "font/ttf",
  ["woff"]          = "font/woff",
  ["woff2"]         = "font/woff2",
  ["avif"]          = "image/avif",
  ["bmp"]           = "image/bmp",
  ["cgm"]           = "image/cgm",
  ["g3"]            = "image/g3fax",
  ["gif"]           = "image/gif",
  ["ief"]           = "image/ief",
  ["jpe"]           = "image/jpeg",
  ["jpeg"]          = "image/jpeg",
  ["jpg"]           = "image/jpeg",
  ["jxl"]           = "image/jxl",
  ["ktx"]           = "image/ktx",
  ["png"]           = "image/png",
  ["btif"]          = "image/prs.btif",
  ["sgi"]           = "image/sgi",
  ["svg"]           = "image/svg+xml",
  ["svgz"]          = "image/svg+xml",
  ["tif"]           = "image/tiff",
  ["tiff"]          = "image/tiff",
  ["psd"]           = "image/vnd.adobe.photoshop",
  ["uvg"]           = "image/vnd.dece.graphic",
  ["uvi"]           = "image/vnd.dece.graphic",
  ["uvvg"]          = "image/vnd.dece.graphic",
  ["uvvi"]          = "image/vnd.dece.graphic",
  ["djv"]           = "image/vnd.djvu",
  ["djvu"]          = "image/vnd.djvu",
--["sub"]           = "image/vnd.dvb.subtitle", -- duplicate extension
  ["dwg"]           = "image/vnd.dwg",
  ["dxf"]           = "image/vnd.dxf",
  ["fbs"]           = "image/vnd.fastbidsheet",
  ["fpx"]           = "image/vnd.fpx",
  ["fst"]           = "image/vnd.fst",
  ["mmr"]           = "image/vnd.fujixerox.edmics-mmr",
  ["rlc"]           = "image/vnd.fujixerox.edmics-rlc",
  ["mdi"]           = "image/vnd.ms-modi",
  ["wdp"]           = "image/vnd.ms-photo",
  ["npx"]           = "image/vnd.net-fpx",
  ["wbmp"]          = "image/vnd.wap.wbmp",
  ["xif"]           = "image/vnd.xiff",
  ["webp"]          = "image/webp",
  ["3ds"]           = "image/x-3ds",
  ["ras"]           = "image/x-cmu-raster",
  ["cmx"]           = "image/x-cmx",
  ["fh"]            = "image/x-freehand",
  ["fh4"]           = "image/x-freehand",
  ["fh5"]           = "image/x-freehand",
  ["fh7"]           = "image/x-freehand",
  ["fhc"]           = "image/x-freehand",
  ["ico"]           = "image/x-icon",
  ["sid"]           = "image/x-mrsid-image",
  ["pcx"]           = "image/x-pcx",
  ["pct"]           = "image/x-pict",
  ["pic"]           = "image/x-pict",
  ["pnm"]           = "image/x-portable-anymap",
  ["pbm"]           = "image/x-portable-bitmap",
  ["pgm"]           = "image/x-portable-graymap",
  ["ppm"]           = "image/x-portable-pixmap",
  ["rgb"]           = "image/x-rgb",
  ["tga"]           = "image/x-tga",
  ["xbm"]           = "image/x-xbitmap",
  ["xpm"]           = "image/x-xpixmap",
  ["xwd"]           = "image/x-xwindowdump",
  ["eml"]           = "message/rfc822",
  ["mime"]          = "message/rfc822",
  ["iges"]          = "model/iges",
  ["igs"]           = "model/iges",
  ["mesh"]          = "model/mesh",
  ["msh"]           = "model/mesh",
  ["silo"]          = "model/mesh",
  ["dae"]           = "model/vnd.collada+xml",
  ["dwf"]           = "model/vnd.dwf",
  ["gdl"]           = "model/vnd.gdl",
  ["gtw"]           = "model/vnd.gtw",
  ["vtu"]           = "model/vnd.vtu",
  ["vrml"]          = "model/vrml",
  ["wrl"]           = "model/vrml",
  ["x3db"]          = "model/x3d+binary",
  ["x3dbz"]         = "model/x3d+binary",
  ["x3dv"]          = "model/x3d+vrml",
  ["x3dvz"]         = "model/x3d+vrml",
  ["x3d"]           = "model/x3d+xml",
  ["x3dz"]          = "model/x3d+xml",
  ["appcache"]      = "text/cache-manifest",
  ["ics"]           = "text/calendar",
  ["ifb"]           = "text/calendar",
  ["css"]           = "text/css",
  ["csv"]           = "text/csv",
  ["htm"]           = "text/html",
  ["html"]          = "text/html",
  ["js"]            = "text/javascript",
  ["mjs"]           = "text/javascript",
  ["n3"]            = "text/n3",
  ["conf"]          = "text/plain",
  ["def"]           = "text/plain",
  ["in"]            = "text/plain",
  ["list"]          = "text/plain",
  ["log"]           = "text/plain",
  ["text"]          = "text/plain",
  ["txt"]           = "text/plain",
  ["dsc"]           = "text/prs.lines.tag",
  ["rtx"]           = "text/richtext",
  ["sgm"]           = "text/sgml",
  ["sgml"]          = "text/sgml",
  ["tsv"]           = "text/tab-separated-values",
  ["man"]           = "text/troff",
  ["me"]            = "text/troff",
  ["ms"]            = "text/troff",
  ["roff"]          = "text/troff",
  ["t"]             = "text/troff",
  ["tr"]            = "text/troff",
  ["ttl"]           = "text/turtle",
  ["uri"]           = "text/uri-list",
  ["uris"]          = "text/uri-list",
  ["urls"]          = "text/uri-list",
  ["vcard"]         = "text/vcard",
  ["curl"]          = "text/vnd.curl",
  ["dcurl"]         = "text/vnd.curl.dcurl",
  ["mcurl"]         = "text/vnd.curl.mcurl",
  ["scurl"]         = "text/vnd.curl.scurl",
--["sub"]           = "text/vnd.dvb.subtitle", -- duplicate extension
  ["fly"]           = "text/vnd.fly",
  ["flx"]           = "text/vnd.fmi.flexstor",
  ["gv"]            = "text/vnd.graphviz",
  ["3dml"]          = "text/vnd.in3d.3dml",
  ["spot"]          = "text/vnd.in3d.spot",
  ["jad"]           = "text/vnd.sun.j2me.app-descriptor",
  ["wml"]           = "text/vnd.wap.wml",
  ["wmls"]          = "text/vnd.wap.wmlscript",
  ["asm"]           = "text/x-asm",
  ["s"]             = "text/x-asm",
  ["c"]             = "text/x-c",
  ["cc"]            = "text/x-c",
  ["cpp"]           = "text/x-c",
  ["cxx"]           = "text/x-c",
  ["dic"]           = "text/x-c",
  ["h"]             = "text/x-c",
  ["hh"]            = "text/x-c",
  ["f"]             = "text/x-fortran",
  ["f77"]           = "text/x-fortran",
  ["f90"]           = "text/x-fortran",
  ["for"]           = "text/x-fortran",
  ["java"]          = "text/x-java-source",
  ["nfo"]           = "text/x-nfo",
  ["opml"]          = "text/x-opml",
  ["p"]             = "text/x-pascal",
  ["pas"]           = "text/x-pascal",
  ["etx"]           = "text/x-setext",
  ["sfv"]           = "text/x-sfv",
  ["uu"]            = "text/x-uuencode",
  ["vcs"]           = "text/x-vcalendar",
  ["vcf"]           = "text/x-vcard",
  ["3gp"]           = "video/3gpp",
  ["3g2"]           = "video/3gpp2",
  ["h261"]          = "video/h261",
  ["h263"]          = "video/h263",
  ["h264"]          = "video/h264",
  ["jpgv"]          = "video/jpeg",
  ["jpgm"]          = "video/jpm",
  ["jpm"]           = "video/jpm",
  ["mj2"]           = "video/mj2",
  ["mjp2"]          = "video/mj2",
  ["m2t"]           = "video/mp2t",
  ["m2ts"]          = "video/mp2t",
  ["mts"]           = "video/mp2t",
  ["ts"]            = "video/mp2t",
  ["mp4"]           = "video/mp4",
  ["mp4v"]          = "video/mp4",
  ["mpg4"]          = "video/mp4",
  ["m1v"]           = "video/mpeg",
  ["m2v"]           = "video/mpeg",
  ["mpe"]           = "video/mpeg",
  ["mpeg"]          = "video/mpeg",
  ["mpg"]           = "video/mpeg",
  ["ogv"]           = "video/ogg",
  ["mov"]           = "video/quicktime",
  ["qt"]            = "video/quicktime",
  ["uvh"]           = "video/vnd.dece.hd",
  ["uvvh"]          = "video/vnd.dece.hd",
  ["uvm"]           = "video/vnd.dece.mobile",
  ["uvvm"]          = "video/vnd.dece.mobile",
  ["uvp"]           = "video/vnd.dece.pd",
  ["uvvp"]          = "video/vnd.dece.pd",
  ["uvs"]           = "video/vnd.dece.sd",
  ["uvvs"]          = "video/vnd.dece.sd",
  ["uvv"]           = "video/vnd.dece.video",
  ["uvvv"]          = "video/vnd.dece.video",
  ["dvb"]           = "video/vnd.dvb.file",
  ["fvt"]           = "video/vnd.fvt",
  ["m4u"]           = "video/vnd.mpegurl",
  ["mxu"]           = "video/vnd.mpegurl",
  ["pyv"]           = "video/vnd.ms-playready.media.pyv",
  ["uvu"]           = "video/vnd.uvvu.mp4",
  ["uvvu"]          = "video/vnd.uvvu.mp4",
  ["viv"]           = "video/vnd.vivo",
  ["webm"]          = "video/webm",
  ["f4v"]           = "video/x-f4v",
  ["fli"]           = "video/x-fli",
  ["flv"]           = "video/x-flv",
  ["m4v"]           = "video/x-m4v",
  ["mk3d"]          = "video/x-matroska",
  ["mks"]           = "video/x-matroska",
  ["mkv"]           = "video/x-matroska",
  ["mng"]           = "video/x-mng",
  ["asf"]           = "video/x-ms-asf",
  ["asx"]           = "video/x-ms-asf",
  ["vob"]           = "video/x-ms-vob",
  ["wm"]            = "video/x-ms-wm",
  ["wmv"]           = "video/x-ms-wmv",
  ["wmx"]           = "video/x-ms-wmx",
  ["wvx"]           = "video/x-ms-wvx",
  ["avi"]           = "video/x-msvideo",
  ["movie"]         = "video/x-sgi-movie",
  ["smv"]           = "video/x-smv",
  ["ice"]           = "x-conference/x-cooltalk",
}

end)(require)

V['mimetypes.extensions'] = (function(require)
-- Load the generated mime types list from Apache httpd
local extensions = require("mimetypes.generated")

-- Add an additional set of entries
-- (originally in lua-mimetypes, but not in Apache httpd list)
extensions["diff"]         = "text/x-diff"
extensions["pyo"]          = "application/x-python-code"
extensions["pyc"]          = "application/x-python-code"
extensions["pwz"]          = "application/vnd.ms-powerpoint"
extensions["pl"]           = "text/x-perl"
extensions["manifest"]     = "text/cache-manifest"
extensions["md"]           = "text/x-markdown"
extensions["mht"]          = "message/rfc822"
extensions["py"]           = "text/x-python"
extensions["ppa"]          = "application/vnd.ms-powerpoint"
extensions["ru"]           = "text/x-ruby"
extensions["rb"]           = "text/x-ruby"
extensions["o"]            = "application/octet-stream"
extensions["gemspec"]      = "text/x-ruby"
extensions["xpdl"]         = "application/xml"
extensions["a"]            = "application/octet-stream"
extensions["rpm"]          = "application/x-redhat-package-manager"
extensions["xlb"]          = "application/vnd.ms-excel"
extensions["yaml"]         = "text/yaml"
extensions["wiz"]          = "application/msword"
extensions["lua"]          = "text/x-lua"
extensions["nws"]          = "message/rfc822"
extensions["pm"]           = "text/x-perl"
extensions["mhtml"]        = "message/rfc822"
extensions["gz"]           = "application/x-gzip"
extensions["ksh"]          = "text/plain"
extensions["rockspec"]     = "text/x-lua"
extensions["yml"]          = "text/yml"
extensions["mpa"]          = "video/mpeg"


return extensions
end)(require)

V['mimetypes.filenames'] = (function(require)
-- This contains filename overrides for certain files, like README files.

return {
    COPYING             = 'text/plain',
    LICENSE             = 'text/plain',
    Makefile            = 'text/x-makefile',
    README              = 'text/plain',
}

end)(require)

V.mimetypes = (function(require)
-- mimetypes.lua
-- Version 1.1.0

--[[
Copyright (c) 2011 Matthew "LeafStorm" Frazier

Permission is hereby granted, free of charge, to any person
obtaining a copy of this software and associated documentation
files (the "Software"), to deal in the Software without
restriction, including without limitation the rights to use,
copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the
Software is furnished to do so, subject to the following
conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
OTHER DEALINGS IN THE SOFTWARE.

======

In addition, the MIME types contained in the Software were
originally obtained from the Python 2.7.1 ``mimetypes.py`` module,
though they have been considerably modified and augmented.
Said file was made available under the Python Software Foundation
license (http://python.org/psf/license/).
]]

-- This table is the one that actually contains the exported functions.

local mimetypes = {}

mimetypes.version = '1.1.0'


-- Extracts the extension from a filename and returns it.
-- The extension must be at the end of the string, and preceded by a dot and
-- at least one other character. Only the last part will be returned (so
-- "package-1.2.tar.gz" will return "gz").
-- If there is no extension, this function will return nil.

local function extension (filename)
    return filename:match(".+%.([%a%d]+)$")
end


-- Creates a deep copy of the given table.

local function copy (tbl)
    local ntbl = {}
    for key, value in pairs(tbl) do
        if type(value) == 'table' then
            ntbl[key] = copy(value)
        else
            ntbl[key] = value
        end
    end
    return ntbl
end


-- This is the default MIME type database.
-- It is a table with two members - "extensions" and "filenames".
-- The filenames table maps complete file names (like README) to MIME types.
-- The extensions just maps the files' extensions (like jpg) to types.

local defaultdb = {
    extensions = require("mimetypes.extensions"),
    filenames = require("mimetypes.filenames"),
}



-- Creates a copy of the MIME types database for customization.

function mimetypes.copy (db)
    db = db or defaultdb
    return copy(db)
end


-- Guesses the MIME type of the file with the given name.
-- It is returned as a string. If the type cannot be guessed, then nil is
-- returned.

function mimetypes.guess (filename, db)
    db = db or defaultdb
    if db.filenames[filename] then
        return db.filenames[filename]
    end
    local ext = extension(filename)
    if ext then
        return db.extensions[ext]
    end
    return nil
end

return mimetypes

end)(require)

return V
