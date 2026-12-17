local markup = require("folio.formats.markup")
local text = require("folio.formats.text")
local txt = require("folio.formats.txt")
local M = {}

local function unquote(value)
  return (value:gsub("%%(%x%x)", function(hex)
    return string.char(tonumber(hex, 16))
  end))
end

local function resolve(base, href)
  local path, fragment = href:match("^([^#]*)#?(.*)$")
  if path:match("^%a[%w+.-]*:") or path:sub(1, 2) == "//" then
    return
  end
  path = unquote((path:gsub("%?.*$", "")))
  if path == "" then
    return base, unquote(fragment)
  end
  local directory = path:sub(1, 1) == "/" and "" or (base:match("^(.*/)") or "")
  local parts = {}
  for part in (directory .. path):gmatch("[^/]+") do
    if part == ".." then
      if #parts == 0 then
        return
      end
      parts[#parts] = nil
    elseif part ~= "." then
      parts[#parts + 1] = part
    end
  end
  return table.concat(parts, "/"), unquote(fragment)
end

function M.load(path)
  if vim.fn.executable("unzip") == 0 then
    error("EPUB requires unzip on PATH", 0)
  end
  local function read(member)
    local pattern = member:gsub("[\\%[%]*?]", "\\%0")
    local result = vim.system({ "unzip", "-p", path, pattern }, { env = { UNZIP = "", UNZIPOPT = "" } }):wait()
    if result.code ~= 0 then
      error("Cannot read EPUB member " .. member .. ": " .. vim.trim(result.stderr or ""), 0)
    end
    return text.decode(result.stdout)
  end
  local container = markup.parse(read("META-INF/container.xml"))
  local rootfile = markup.named(container, "rootfile")
  local opf_path = rootfile and rootfile.attrs["full-path"]
  if not opf_path then
    error("Invalid EPUB: container.xml has no rootfile", 0)
  end
  local opf = markup.named(markup.parse(read(opf_path)), "package")
  local spine = opf and markup.named(opf, "spine")
  if not spine then
    error("Invalid EPUB: package has no spine", 0)
  end

  local metadata = markup.named(opf, "metadata")
  local title = metadata and vim.trim(markup.plain(markup.named(metadata, "title")))
  local manifest, nav, ncx = {}, nil, nil
  for _, item in ipairs(markup.children(markup.named(opf, "manifest"), "item")) do
    local attrs = item.attrs
    if attrs.id and attrs.href then
      local target = resolve(opf_path, attrs.href)
      manifest[attrs.id] = target
      if (" " .. (attrs.properties or "") .. " "):find("%snav%s") then
        nav = target
      elseif attrs["media-type"] == "application/x-dtbncx+xml" then
        ncx = target
      end
    end
  end
  ncx = manifest[spine.attrs.toc] or ncx

  local labels = {}
  local function add_label(base, href, label)
    if href and label ~= "" then
      local target, id = resolve(base, href)
      if target then
        labels[target] = labels[target] or {}
        labels[target][#labels[target] + 1] = { id = id, title = label }
      end
    end
  end
  if nav then
    local tree = markup.parse(read(nav), true)
    local toc = markup.first(tree, function(node)
      return node.name == "nav" and ((" " .. (node.attrs["epub:type"] or "") .. " "):find("%stoc%s")
        or node.attrs.role == "doc-toc")
    end) or markup.named(tree, "nav")
    if toc then
      markup.walk(toc, function(node)
        if node.name == "a" then
          add_label(nav, node.attrs.href, vim.trim(markup.plain(node)))
        end
      end)
    end
  end
  if ncx and not next(labels) then
    local tree = markup.parse(read(ncx))
    markup.walk(tree, function(node)
      if node.name == "navpoint" then
        local label = markup.children(node, "navlabel")[1]
        local content = markup.children(node, "content")[1]
        if label and content then
          add_label(ncx, content.attrs.src, vim.trim(markup.plain(label)))
        end
      end
    end)
  end

  local sections, has_toc = {}, false
  for _, entry in ipairs(markup.children(spine, "itemref")) do
    local target = manifest[entry.attrs.idref]
    if not target then
      error("Invalid EPUB: spine references a missing manifest item", 0)
    end
    local tree = markup.parse(read(target), true)
    local body = markup.named(tree, "body") or tree
    local body_text, ids = markup.plain(body)
    local heading = markup.first(body, function(node)
      return node.name and node.name:match("^h[1-6]$")
    end)
    local chapter_title = vim.trim(markup.plain(heading or markup.named(tree, "title")))
    if chapter_title == "" then
      chapter_title = "Chapter " .. (#sections + 1)
    end
    local starts, seen = {}, {}
    for _, label in ipairs(labels[target] or {}) do
      local at = label.id == "" and 1 or ids[label.id]
      if at and not seen[at] then
        starts[#starts + 1] = { at = at, title = label.title, toc = true }
        seen[at] = true
      end
    end
    table.sort(starts, function(a, b)
      return a.at < b.at
    end)
    if not starts[1] or starts[1].at > 1 then
      table.insert(starts, 1, { at = 1, title = chapter_title })
    end
    for index, start in ipairs(starts) do
      local after = starts[index + 1] and starts[index + 1].at or (#body_text + 1)
      local content = body_text:sub(start.at, after - 1)
      if content:find("%S") then
        sections[#sections + 1] = { title = start.title, text = content, toc = start.toc }
        has_toc = has_toc or start.toc == true
      end
    end
  end

  local chapters, previous_inferred = {}, false
  for _, section in ipairs(sections) do
    local headings = 0
    local parts = text.split(section.text, function(line)
      local title = txt.heading(line)
      if title then
        headings = headings + 1
      end
      return title
    end)
    -- A heading at the start of a TOC section is already represented by its anchor.
    local has_prefix = #parts > headings
    local unlisted = section.toc and not has_prefix and headings - 1 or headings
    local inferred = unlisted >= (has_toc and 3 or 1)
    if inferred then
      if has_prefix or section.toc then
        parts[1].title = section.title
      end
      local first = 1
      if has_prefix and previous_inferred and not section.toc then
        -- A spine file can start mid-chapter before its first heading.
        local previous = chapters[#chapters]
        previous.text = vim.trim(previous.text) .. "\n\n" .. vim.trim(parts[1].text)
        first = 2
      end
      vim.list_extend(chapters, parts, first)
    else
      chapters[#chapters + 1] = { title = section.title, text = section.text }
    end
    previous_inferred = inferred
  end
  return { title = title, chapters = chapters }
end

return M
