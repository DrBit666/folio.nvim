local M = {}

local entities = {
  amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ",
  ensp = " ", emsp = " ", thinsp = " ", ndash = "–", mdash = "—", hellip = "…",
  lsquo = "‘", rsquo = "’", ldquo = "“", rdquo = "”", laquo = "«", raquo = "»",
  bull = "•", middot = "·", copy = "©", reg = "®", trade = "™", deg = "°",
  euro = "€", pound = "£", yen = "¥", cent = "¢", times = "×", divide = "÷",
  eacute = "é", Eacute = "É", aacute = "á", agrave = "à", ouml = "ö", uuml = "ü",
  szlig = "ß", ccedil = "ç", ntilde = "ñ", shy = "",
}

function M.decode(text)
  return (text:gsub("&([#%w]+);", function(entity)
    local hex = entity:match("^#[xX]([%da-fA-F]+)$")
    local decimal = entity:match("^#(%d+)$")
    local number = hex and tonumber(hex, 16) or decimal and tonumber(decimal)
    if number then
      if number == 0 or number > 0x10ffff or (number >= 0xd800 and number <= 0xdfff) then
        return "�"
      end
      return vim.fn.nr2char(number)
    end
    return entities[entity] or "&" .. entity .. ";"
  end))
end

local void = {}
for name in ("area base br col embed hr img input link meta param source track wbr"):gmatch("%S+") do
  void[name] = true
end

local function tag_end(text, cursor, declaration)
  local depth = 0
  while cursor <= #text do
    local at = text:find(declaration and "[>'\"%[%]]" or "[>'\"]", cursor)
    if not at then
      return nil
    end
    local char = text:sub(at, at)
    if char == ">" and depth == 0 then
      return at
    elseif char == "'" or char == '"' then
      at = text:find(char, at + 1, true)
      if not at then
        return nil
      end
    elseif char == "[" then
      depth = depth + 1
    elseif char == "]" then
      depth = math.max(0, depth - 1)
    end
    cursor = at + 1
  end
end

local function attributes(rest)
  local result, cursor = {}, 1
  while true do
    local _, last, key = rest:find("%s*([%w_:.-]+)%s*=%s*", cursor)
    if not last then
      return result
    end
    local first = last + 1
    local quote = rest:sub(first, first)
    local finish
    if quote == "'" or quote == '"' then
      first = first + 1
      finish = rest:find(quote, first, true)
      if not finish then
        return result
      end
      cursor = finish + 1
    else
      finish = rest:find("%s", first) or (#rest + 1)
      cursor = finish
    end
    result[key:lower()] = M.decode(rest:sub(first, finish - 1))
  end
end

function M.parse(text, html)
  local root = { children = {} }
  local stack, cursor = { root }, 1
  local lower = html and text:lower()
  local function add(value)
    local children = stack[#stack].children
    children[#children + 1] = value
  end
  while cursor <= #text do
    local first = text:find("<", cursor, true) or (#text + 1)
    if first > cursor then
      add(M.decode(text:sub(cursor, first - 1)))
    end
    if first > #text then
      break
    elseif text:sub(first, first + 3) == "<!--" then
      local _, last = text:find("-->", first + 4, true)
      cursor = (last or #text) + 1
    elseif text:sub(first, first + 8) == "<![CDATA[" then
      local last = text:find("]]>", first + 9, true)
      add(text:sub(first + 9, last and last - 1 or #text))
      cursor = last and last + 3 or #text + 1
    else
      local initial = text:sub(first + 1, first + 1)
      local closing, name, after = text:match("^<(/?)([%a_][%w_:.-]*)()", first)
      local is_declaration = initial == "!" or initial == "?"
      local last = (name or is_declaration) and tag_end(text, after or first + 2, initial == "!")
      if not last then
        add("<")
        cursor = first + 1
      else
        cursor = last + 1
        if name then
          name = name:lower():match("[^:]+$")
          if closing == "/" then
            for index = #stack, 2, -1 do
              if stack[index].name == name then
                for depth = #stack, index, -1 do
                  stack[depth] = nil
                end
                break
              end
            end
          else
            local rest = text:sub(after, last - 1)
            local self_closing = rest:match("/%s*$")
            if self_closing then
              rest = rest:gsub("/%s*$", "")
            end
            local node = { name = name, attrs = attributes(rest), children = {} }
            add(node)
            if html and not self_closing and (name == "script" or name == "style") then
              local _, ending = lower:find("</" .. name .. "%s*>", cursor)
              cursor = (ending or #text) + 1
            elseif not self_closing and not (html and void[name]) then
              stack[#stack + 1] = node
            end
          end
        end
      end
    end
  end
  return root
end

function M.walk(node, visit)
  if type(node) == "table" and visit(node) ~= false then
    for _, child in ipairs(node.children) do
      M.walk(child, visit)
    end
  end
end

function M.first(node, predicate)
  if type(node) ~= "table" then
    return nil
  end
  if predicate(node) then
    return node
  end
  for _, child in ipairs(node.children) do
    local found = M.first(child, predicate)
    if found then
      return found
    end
  end
end

function M.named(node, name)
  return M.first(node, function(child)
    return child.name == name
  end)
end

function M.children(node, name)
  local result = {}
  for _, child in ipairs(node and node.children or {}) do
    if type(child) == "table" and child.name == name then
      result[#result + 1] = child
    end
  end
  return result
end

local blocks = {}
for name in ("address article aside blockquote caption dd details div dl dt figcaption figure footer form "
    .. "h1 h2 h3 h4 h5 h6 header hr li main nav ol p poem pre section stanza table title tr ul v"):gmatch("%S+") do
  blocks[name] = true
end

local skipped = { head = true, script = true, style = true, template = true, binary = true }

function M.plain(node, ignore_sections)
  local parts, ids, length, breaks, last = {}, {}, 0, 0, ""
  local function add(value)
    if value ~= "" then
      parts[#parts + 1] = value
      length = length + #value
      last = value:sub(-1)
    end
  end
  local function visit(item, pre)
    if type(item) == "string" then
      if not pre then
        item = item:gsub("%s+", " ")
        if breaks > 0 or last == "" or last:match("%s") then
          item = item:gsub("^ ", "")
        end
      end
      if item ~= "" then
        if length > 0 and breaks > 0 then
          add(string.rep("\n", breaks))
        end
        breaks = 0
        add(item)
      end
      return
    end
    local name, attrs = item.name, item.attrs or {}
    if skipped[name] or (ignore_sections and name == "section") then
      return
    end
    local id = attrs.id or attrs["xml:id"] or (name == "a" and attrs.name)
    if id and not ids[id] then
      ids[id] = length + 1
    end
    if name == "br" or name == "empty-line" then
      breaks = math.max(1, breaks)
      return
    end
    if blocks[name] then
      breaks = math.max(2, breaks)
    end
    for _, child in ipairs(item.children) do
      visit(child, pre or name == "pre")
    end
    if blocks[name] then
      breaks = math.max(2, breaks)
    elseif name == "td" or name == "th" then
      if not last:match("%s") then
        add(" ")
      end
    end
  end
  if node then
    visit(node, false)
  end
  return table.concat(parts), ids
end

return M
