local text = require("folio.formats.text")
local M = {}

local numerals = {}
for char in ("零〇一二三四五六七八九十百千万两壹贰叁肆伍陆柒捌玖拾佰仟萬兩０１２３４５６７８９"):gmatch("[\194-\244][\128-\191]*") do
  numerals[char] = true
end

local function heading(line)
  if #line > 240 then
    return
  end
  local first = line:match("^%s*()")
  if line:sub(first, first + 2) ~= "第" then
    local english = line:match("^[Cc][Hh][Aa][Pp][Tt][Ee][Rr]%s+([%w]+)", first)
    if english and (english:match("^%d+$") or english:lower():match("^[ivxlcdm]+$")) then
      return vim.trim(line)
    end
    return
  end
  line = vim.trim(line)
  for _, suffix in ipairs({ "章", "回", "节", "節" }) do
    local prefix = line:match("^第%s*(.-)%s*" .. suffix)
    if prefix and prefix ~= "" then
      local valid = true
      for char in prefix:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        if not numerals[char] and not char:match("^%d$") then
          valid = false
          break
        end
      end
      if valid then
        return line
      end
    end
  end
end

function M.parse(data)
  return { chapters = text.split(text.decode(data), heading) }
end

function M.load(path)
  return M.parse(text.read(path))
end

return M
