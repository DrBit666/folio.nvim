local M = {}

local defaults = {
  auto_open = false,
  winbar = true,
  max_width = 90,
  padding = 2,
  kinsoku = true,
  keys = {
    next_page = { "<Space>", "<PageDown>", "l", "<Right>", "J", "<C-f>" },
    prev_page = { "<BS>", "<PageUp>", "h", "<Left>", "K", "<C-b>" },
    next_chapter = { "]]" },
    prev_chapter = { "[[" },
    toc = { "t" },
    first = { "gg" },
    last = { "G" },
    close = { "q" },
  },
}

function M.set(options)
  options = options or {}
  local config = vim.deepcopy(defaults)
  for _, name in ipairs({ "auto_open", "winbar", "kinsoku" }) do
    if options[name] ~= nil then
      assert(type(options[name]) == "boolean", name .. " must be a boolean")
      config[name] = options[name]
    end
  end
  for _, name in ipairs({ "max_width", "padding" }) do
    if options[name] ~= nil then
      assert(type(options[name]) == "number" and options[name] >= 0 and options[name] % 1 == 0,
        name .. " must be a non-negative integer")
      config[name] = options[name]
    end
  end
  for action, keys in pairs(options.keys or {}) do
    assert(defaults.keys[action], "Unknown Folio action: " .. action)
    if type(keys) == "string" then
      keys = { keys }
    end
    assert(keys == false or vim.islist(keys), action .. " must be a key, list of keys, or false")
    for _, key in ipairs(keys or {}) do
      assert(type(key) == "string" and key ~= "", action .. " keys must be non-empty strings")
    end
    config.keys[action] = keys or {}
  end
  M.values = config
end

M.set()
return M
