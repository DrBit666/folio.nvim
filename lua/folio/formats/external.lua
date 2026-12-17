local text = require("folio.formats.text")
local txt = require("folio.formats.txt")
local M = {}

M.tools = {
  mobi = "ebook-convert", azw = "ebook-convert", azw3 = "ebook-convert",
  pdf = "pdftotext", docx = "pandoc", odt = "pandoc", rtf = "pandoc",
  rst = "pandoc", org = "pandoc",
}

function M.load(path, extension)
  local tool = M.tools[extension]
  local stat, err = vim.uv.fs_stat(path)
  if not stat then
    error(err, 0)
  end
  local cache = vim.fn.stdpath("cache") .. "/folio"
  local key = vim.fn.sha256(table.concat({ path, stat.mtime.sec, stat.mtime.nsec, stat.size }, "\n"))
  local output = cache .. "/" .. key .. ".txt"
  if vim.uv.fs_stat(output) then
    return txt.load(output)
  end
  if vim.fn.executable(tool) == 0 then
    error("." .. extension .. " requires " .. tool .. " on PATH", 0)
  end
  vim.fn.mkdir(cache, "p", 448)
  local temporary, temp_error = vim.uv.fs_mkdtemp(cache .. "/convert-XXXXXX")
  if not temporary then
    error(temp_error, 0)
  end
  local target = temporary .. "/book.txt"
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
    local renamed, rename_error = vim.uv.fs_rename(target, output)
    if not renamed then
      error(rename_error, 0)
    end
    return parsed
  end)
  vim.uv.fs_unlink(target)
  vim.uv.fs_rmdir(temporary)
  if not ok then
    error(book, 0)
  end
  return book
end

return M
