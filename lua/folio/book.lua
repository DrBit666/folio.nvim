local M = {}

local formats = { txt = "txt", md = "md", markdown = "md", html = "html", htm = "html", fb2 = "fb2", epub = "epub" }

function M.load(path)
  local extension = vim.fn.fnamemodify(path, ":e"):lower()
  local format = formats[extension]
  local book
  if format then
    book = require("folio.formats." .. format).load(path)
  else
    local external = require("folio.formats.external")
    if not external.tools[extension] then
      error("Unsupported format: ." .. extension, 0)
    end
    book = external.load(path, extension)
  end
  book.path = path
  book.title = book.title and book.title ~= "" and book.title or vim.fn.fnamemodify(path, ":t")
  if #book.chapters == 0 then
    book.chapters[1] = { title = "Text", text = "" }
  end
  book.length = 0
  for _, chapter in ipairs(book.chapters) do
    chapter.text = vim.trim(chapter.text)
    chapter.start = book.length
    chapter.length = vim.str_utfindex(chapter.text, "utf-32")
    book.length = book.length + chapter.length
  end
  return book
end

return M
