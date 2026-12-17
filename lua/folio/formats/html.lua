local markup = require("folio.formats.markup")
local text = require("folio.formats.text")
local M = {}

function M.load(path)
  local root = markup.parse(text.decode(text.read(path)), true)
  local head = markup.named(root, "head")
  local title = head and vim.trim(markup.plain(markup.named(head, "title")))
  local body = markup.named(root, "body") or root
  return { title = title, chapters = { { title = "Text", text = markup.plain(body) } } }
end

return M
