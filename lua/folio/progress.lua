local M = {}
local pending, scheduled = {}, false

local function paths()
  local directory = vim.fn.stdpath("data") .. "/folio"
  return directory, directory .. "/progress.json"
end

local function read(path)
  local file = io.open(path, "rb")
  if not file then
    return {}
  end
  local content = file:read("*a")
  file:close()
  local ok, data = pcall(vim.json.decode, content or "")
  return ok and type(data) == "table" and not vim.islist(data) and data or {}
end

function M.get(book)
  local _, path = paths()
  return pending[book] or read(path)[book]
end

local function write()
  local directory, path = paths()
  vim.fn.mkdir(directory, "p", 448)
  local data = read(path)
  for book, position in pairs(pending) do
    data[book] = position
  end
  local encoded = vim.json.encode(data)
  local fd, temp = vim.uv.fs_mkstemp(directory .. "/progress-XXXXXX")
  if not fd then
    error(temp, 0)
  end
  local written, err = vim.uv.fs_write(fd, encoded, 0)
  local closed, close_error = vim.uv.fs_close(fd)
  local renamed, rename_error
  if written == #encoded and closed then
    renamed, rename_error = vim.uv.fs_rename(temp, path)
  end
  if not renamed then
    vim.uv.fs_unlink(temp)
    error(err or close_error or rename_error or "Incomplete progress write", 0)
  end
  pending = {}
end

function M.flush()
  if next(pending) then
    local ok, err = pcall(write)
    if not ok then
      vim.notify("Folio: could not save progress: " .. tostring(err), vim.log.levels.WARN)
    end
  end
end

function M.save(path, chapter, offset)
  pending[path] = { chapter = chapter, offset = offset }
  if not scheduled then
    scheduled = true
    vim.defer_fn(function()
      scheduled = false
      M.flush()
    end, 300)
  end
end

return M
