local api = vim.api
local config = require("folio.config")
local M = {}
local auto_group = api.nvim_create_augroup("FolioAutoOpen", { clear = true })
local patterns = { "*.epub", "*.fb2", "*.mobi", "*.azw", "*.azw3", "*.pdf", "*.docx", "*.odt", "*.rtf" }
for index = #patterns, 1, -1 do
  patterns[#patterns + 1] = patterns[index]:upper()
end
local displaced = {}

function M.open(path, buffer)
  local reader = require("folio.reader")
  local current = reader.current()
  if not path or path == "" then
    path = current and current.book.path or api.nvim_buf_get_name(0)
  end
  if path == "" then
    error("No file to open", 0)
  end
  path = vim.fs.normalize(vim.fn.fnamemodify(path, ":p"), { expand_env = false })
  local stat, err = vim.uv.fs_stat(path)
  if not stat or stat.type ~= "file" then
    error(err or "Not a regular file: " .. path, 0)
  end
  if current and current.book.path == path then
    return current
  end
  return reader.open(require("folio.book").load(path), config.values, buffer)
end

local function hook_zip()
  if not config.values.auto_open or vim.fn.exists("#zip#BufReadCmd") == 0 then
    return
  end
  local entries = api.nvim_get_autocmds({ group = "zip", event = "BufReadCmd" })
  local wanted = {}
  for _, pattern in ipairs(patterns) do
    wanted[pattern] = true
  end
  for _, entry in ipairs(entries) do
    if wanted[entry.pattern] and entry.command and entry.command:find("zip#Browse", 1, true) then
      displaced[entry.pattern] = entry.command
      api.nvim_clear_autocmds({ group = "zip", event = "BufReadCmd", pattern = entry.pattern })
    end
  end
end

function M.setup(options)
  config.set(options)
  api.nvim_clear_autocmds({ group = auto_group })
  if not config.values.auto_open then
    for pattern, command in pairs(displaced) do
      api.nvim_create_autocmd("BufReadCmd", { group = "zip", pattern = pattern, command = command })
    end
    displaced = {}
    return
  end
  hook_zip()
  api.nvim_create_autocmd("SourcePost", {
    group = auto_group, pattern = "*/plugin/zipPlugin.vim", callback = hook_zip,
  })
  api.nvim_create_autocmd("BufReadCmd", {
    group = auto_group,
    pattern = patterns,
    callback = function(event)
      if api.nvim_get_current_buf() ~= event.buf then
        local win = vim.fn.bufwinid(event.buf)
        if win ~= -1 then
          api.nvim_win_call(win, function() M.open(event.file, event.buf) end)
          return
        end
        -- A hidden buffer can be loaded before it has a window to paginate in.
        api.nvim_create_autocmd("BufEnter", {
          group = auto_group, buffer = event.buf, once = true,
          callback = function() M.open(event.file, event.buf) end,
        })
        return
      end
      M.open(event.file, event.buf)
    end,
  })
end

function M.command(action, argument)
  local reader = require("folio.reader")
  local current = reader.current()
  if not current then
    error("The current window has no Folio book", 0)
  end
  if action == "goto_percent" then
    argument = tonumber(argument)
    if not argument or argument ~= argument or argument < 0 or argument > 100 then
      error("Expected a percentage from 0 to 100", 0)
    end
  end
  reader[action](current, argument)
end

return M
