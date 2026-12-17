local M = {}

function M.read(path)
  local file, err = io.open(path, "rb")
  if not file then
    error(err, 0)
  end
  local data, read_error = file:read("*a")
  file:close()
  if not data then
    error(read_error, 0)
  end
  return data
end

local function continuation(byte)
  return byte and byte >= 128 and byte <= 191
end

local function valid_utf8(text)
  if not text:find("[\128-\255]") then
    return true
  end
  local index = 1
  while index <= #text do
    if text:byte(index) < 128 then
      -- Find the next non-ASCII byte in one operation for mixed text.
      index = text:find("[\128-\255]", index) or (#text + 1)
    else
      local a, b = text:byte(index), text:byte(index + 1)
      if a >= 194 and a <= 223 and continuation(b) then
        index = index + 2
      elseif a >= 224 and a <= 239 and continuation(b) and continuation(text:byte(index + 2))
          and (a ~= 224 or b >= 160) and (a ~= 237 or b <= 159) then
        index = index + 3
      elseif a >= 240 and a <= 244 and continuation(b) and continuation(text:byte(index + 2)) and continuation(text:byte(index + 3))
          and (a ~= 240 or b >= 144) and (a ~= 244 or b <= 143) then
        index = index + 4
      else
        return false
      end
    end
  end
  return true
end

function M.normalize(data)
  if data:sub(1, 3) == "\239\187\191" then
    data = data:sub(4)
  end
  if data:find("\r", 1, true) then
    data = data:gsub("\r\n?", "\n")
  end
  if data:find("\0", 1, true) then
    data = data:gsub("%z", "�")
  end
  return data
end

function M.decode(data)
  if not valid_utf8(data) then
    local ok, converted = pcall(require("folio.formats.gb18030").decode, data)
    if not ok or not converted or converted == "" or not valid_utf8(converted) then
      error("Cannot decode text as UTF-8 or GB18030", 0)
    end
    data = converted
  end
  return M.normalize(data)
end

function M.split(text, heading)
  local chapters, start, title = {}, 1, nil
  for first, line in (text .. "\n"):gmatch("()([^\n]*)\n()") do
    local name = #line <= 512 and heading(line)
    if name then
      local previous = text:sub(start, first - 1)
      if title or previous:find("%S") then
        chapters[#chapters + 1] = { title = title or "Preface", text = previous }
      end
      start, title = first, name
    end
  end
  chapters[#chapters + 1] = { title = title or "Text", text = text:sub(start) }
  return chapters
end

return M
