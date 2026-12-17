local text = require("folio.formats.text")
local M = {}

function M.load(path)
  local fence
  return { chapters = text.split(text.decode(text.read(path)), function(line)
    local marker, tail = line:match("^ ? ? ?([\x60~][\x60~][\x60~]+)(.*)$")
    if marker and marker:match("^" .. marker:sub(1, 1) .. "+$") then
      if not fence then
        fence = marker
      elseif marker:sub(1, 1) == fence:sub(1, 1) and #marker >= #fence and not tail:find("%S") then
        fence = nil
      end
      return
    end
    if not fence then
      local hashes, title = line:match("^ ? ? ?(#+)%s+(.+)$")
      if hashes and #hashes <= 6 then
        return vim.trim((title:gsub("%s+#+%s*$", "")))
      end
    end
  end) }
end

return M
