local markup = require("folio.formats.markup")
local text = require("folio.formats.text")
local M = {}

function M.load(path)
  local root = markup.named(markup.parse(text.decode(text.read(path))), "fictionbook")
  if not root then
    error("Invalid FB2 file: missing FictionBook element", 0)
  end
  local title = vim.trim(markup.plain(markup.named(root, "book-title")))
  local chapters = {}

  local function add_section(node, name)
    local children = {}
    local function flush()
      local body = markup.plain({ children = children })
      if body:find("%S") then
        chapters[#chapters + 1] = { title = name, text = body }
      end
      children = {}
    end
    for _, child in ipairs(node.children) do
      if type(child) == "table" and child.name == "section" then
        flush()
        local heading = vim.trim(markup.plain(markup.children(child, "title")[1])):gsub("%s+", " ")
        add_section(child, heading ~= "" and heading or ("Section " .. (#chapters + 1)))
      else
        children[#children + 1] = child
      end
    end
    flush()
  end

  for _, body in ipairs(markup.children(root, "body")) do
    add_section(body, body.attrs.name or "Text")
  end
  return { title = title, chapters = chapters }
end

return M
