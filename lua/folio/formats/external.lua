local text = require("folio.formats.text")
local txt = require("folio.formats.txt")
local M = {}

M.tools = {
  mobi = "ebook-convert", azw = "ebook-convert", azw3 = "ebook-convert",
  pdf = "pdftotext", docx = "pandoc", odt = "pandoc", rtf = "pandoc",
  rst = "pandoc", org = "pandoc",
}

local function read_title(tool, path)
  local metadata = ({ ["ebook-convert"] = "ebook-meta", pdftotext = "pdfinfo" })[tool]
  if not metadata or vim.fn.executable(metadata) == 0 then
    return
  end
  local ok, result = pcall(function()
    return vim.system({ metadata, path }, { env = { LC_ALL = "C" }, text = true }):wait()
  end)
  if ok and result.code == 0 then
    for line in (result.stdout or ""):gmatch("[^\n]+") do
      local title = line:match("^Title%s*:%s*(.-)%s*$")
      if title and title ~= "" then
        return title
      end
    end
  end
end

local function load_cached(directory)
  local book = txt.load(directory .. "/book.txt")
  book.title = text.read(directory .. "/title")
  return book
end

function M.load(path, extension)
  local tool = M.tools[extension]
  local stat, err = vim.uv.fs_stat(path)
  if not stat then
    error(err, 0)
  end
  local cache = vim.fn.stdpath("cache") .. "/folio"
  local key = vim.fn.sha256(table.concat({ path, stat.mtime.sec, stat.mtime.nsec, stat.size }, "\n"))
  local output = cache .. "/" .. key
  if vim.uv.fs_stat(output) then
    return load_cached(output)
  end
  local legacy = output .. ".txt"
  local can_convert = vim.fn.executable(tool) == 1
  if (tool == "pandoc" or not can_convert) and vim.uv.fs_stat(legacy) then
    return txt.load(legacy)
  end
  if not can_convert then
    error("." .. extension .. " requires " .. tool .. " on PATH", 0)
  end
  vim.fn.mkdir(cache, "p", 448)
  local temporary, temp_error = vim.uv.fs_mkdtemp(cache .. "/convert-XXXXXX")
  if not temporary then
    error(temp_error, 0)
  end
  local target = temporary .. "/book.txt"
  local title_path = temporary .. "/title"
  local command
  if tool == "ebook-convert" then
    command = { tool, path, target }
  elseif tool == "pdftotext" then
    command = { tool, "-enc", "UTF-8", "-nopgbrk", path, target }
  else
    command = { tool, "-t", "plain", "--wrap=none", "-o", target, path }
  end
  local ok, book = pcall(function()
    local result = vim.system(command):wait()
    if result.code ~= 0 then
      error(tool .. " failed: " .. vim.trim(result.stderr or ""), 0)
    end
    local parsed = txt.parse(text.read(target))
    parsed.title = read_title(tool, path)
    if vim.fn.writefile({ parsed.title or "" }, title_path, "b") ~= 0 then
      error("Cannot write converted book title to cache", 0)
    end
    -- Publish text and title together so readers only see a complete entry.
    local renamed, rename_error = vim.uv.fs_rename(temporary, output)
    if not renamed then
      if vim.uv.fs_stat(output) then
        return load_cached(output)
      end
      error(rename_error, 0)
    end
    return parsed
  end)
  vim.uv.fs_unlink(target)
  vim.uv.fs_unlink(title_path)
  vim.uv.fs_rmdir(temporary)
  if not ok then
    error(book, 0)
  end
  return book
end

return M
