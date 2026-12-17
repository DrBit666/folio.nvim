local M = {}
local forbidden = {}
for char in ("，。、；：？！）」』】》〉〕”’…"):gmatch("[\194-\244][\128-\191]*") do
  forbidden[char] = true
end

local function next_byte(text, at)
  local byte = text:byte(at)
  if not byte then
    return at
  end
  return at + (byte < 128 and 1 or byte < 224 and 2 or byte < 240 and 3 or 4)
end

local function ascii_row(text, at, width)
  local preview = text:sub(at, at + width)
  local newline = preview:find("\n", 1, true)
  local row = newline and preview:sub(1, newline - 1) or preview
  if row:find("[^ -~]") then
    return
  end
  if newline or #preview <= width then
    return row, at + #row + (newline and 1 or 0)
  end
  local cut = width
  if preview:sub(width + 1) ~= " " then
    local space = preview:sub(1, width):match("^.*() ")
    if space and preview:sub(1, space - 1):find("%S") then
      cut = space - 1
    end
  end
  local after = text:match("^ *()", at + cut)
  return preview:sub(1, cut), after
end

local function unicode_row(layout, at)
  local text, width = layout.text, layout.width
  local cursor, cells, chars = at, 0, 0
  local word_boundary, boundary_chars, previous, nonspace
  local positions, bytes = {}, {}
  local newline = false
  while cursor <= #text do
    local after = next_byte(text, cursor)
    local char = text:sub(cursor, after - 1)
    if char == "\n" then
      newline = true
      break
    end
    local advance
    if char == "\t" then
      advance = 4 - cells % 4
    else
      advance = layout.widths[char]
      if not advance then
        advance = vim.fn.strdisplaywidth(char)
        layout.widths[char] = advance
      end
    end
    if cells + advance > width then
      if chars == 0 then
        local replacement = char == "\t" and string.rep(" ", width) or "?"
        return replacement, after, 1
      end
      local ascii_word = char:match("^[%w_'%-]$") and previous and previous:match("^[%w_'%-]$")
      if ascii_word and word_boundary then
        cursor, chars = word_boundary, boundary_chars
      elseif layout.kinsoku and forbidden[char] and chars > 1 and previous ~= " " and not forbidden[previous] then
        chars = chars - 1
        cursor = cursor - #previous
      end
      break
    end
    if char == " " or char == "\t" then
      if nonspace and previous ~= " " and previous ~= "\t" then
        word_boundary, boundary_chars = cursor, chars
      end
    else
      nonspace = true
    end
    chars = chars + 1
    bytes[chars] = cursor
    positions[chars] = char == "\t" and string.rep(" ", advance) or char
    cursor, cells, previous = after, cells + advance, char
  end
  local row = table.concat(positions, "", 1, chars)
  while vim.fn.strdisplaywidth(row) > width and chars > 1 do
    cursor = bytes[chars]
    chars = chars - 1
    newline = false
    row = table.concat(positions, "", 1, chars)
  end
  if newline then
    return row, cursor + 1, chars + 1
  end
  local after = text:match("^ *()", cursor)
  return row, after, chars + after - cursor
end

function M.new(text, width, height, kinsoku)
  return {
    text = text, width = width, height = height, kinsoku = kinsoku,
    widths = {}, starts = { { byte = 1, offset = 0 } }, complete = false,
  }
end

function M.page(layout, index)
  local start = assert(layout.starts[index])
  local cursor, offset = start.byte, start.offset
  local lines = {}
  while #lines < layout.height and cursor <= #layout.text do
    local line, after = ascii_row(layout.text, cursor, layout.width)
    local chars
    if line then
      chars = after - cursor
    else
      line, after, chars = unicode_row(layout, cursor)
    end
    lines[#lines + 1] = line
    cursor, offset = after, offset + chars
  end
  if index == #layout.starts then
    if cursor > #layout.text then
      layout.complete = true
    else
      layout.starts[index + 1] = { byte = cursor, offset = offset }
    end
  end
  return lines
end

function M.index(layout, offset)
  local low, high = 1, #layout.starts
  while low < high do
    local middle = math.floor((low + high + 1) / 2)
    if layout.starts[middle].offset <= offset then
      low = middle
    else
      high = middle - 1
    end
  end
  return low
end

return M
