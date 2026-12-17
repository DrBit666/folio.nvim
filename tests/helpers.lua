local M = {}
local root = vim.fn.tempname()
vim.fn.mkdir(root, "p")
vim.env.XDG_DATA_HOME = root .. "/data"
vim.env.XDG_CACHE_HOME = root .. "/cache"
vim.env.XDG_STATE_HOME = root .. "/state"
vim.env.NVIM_LOG_FILE = root .. "/nvim.log"
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.cmd.runtime("plugin/folio.lua")

function M.file(name, content)
  local path = root .. "/" .. name
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local file = assert(io.open(path, "wb"))
  assert(file:write(content))
  assert(file:close())
  return path
end

function M.epub(name, members)
  local directory = root .. "/" .. name .. "-files"
  local archive = root .. "/" .. name .. ".epub"
  local args = { "zip", "-q", archive }
  for member, body in pairs(members) do
    M.file(name .. "-files/" .. member, body)
    args[#args + 1] = member
  end
  local result = vim.system(args, { cwd = directory }):wait()
  assert(result.code == 0, result.stderr)
  return archive
end

function M.cleanup()
  vim.fn.delete(root, "rf")
end

function M.keys(keys)
  vim.api.nvim_feedkeys(vim.keycode(keys), "mx", false)
end

return M
