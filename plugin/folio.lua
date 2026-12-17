if vim.g.loaded_folio then
  return
end
vim.g.loaded_folio = true

local function run(action, ...)
  local ok, err = pcall(action, ...)
  if not ok then
    vim.notify("Folio: " .. tostring(err), vim.log.levels.ERROR)
  end
end

vim.api.nvim_create_user_command("Folio", function(command)
  local path = command.fargs[1]
  if path and path:match("^[%%#]") then
    path = vim.fn.expand(path)
  end
  run(require("folio").open, path)
end, { nargs = "?", complete = "file", desc = "Open a book in Folio" })

for _, spec in ipairs({
  { "FolioToc", "toc", 0, "Show the Folio table of contents" },
  { "FolioGoto", "goto_percent", 1, "Go to a percentage of the book" },
  { "FolioClose", "close", 0, "Close the Folio reader" },
}) do
  vim.api.nvim_create_user_command(spec[1], function(command)
    run(require("folio").command, spec[2], command.args)
  end, { nargs = spec[3], desc = spec[4] })
end
