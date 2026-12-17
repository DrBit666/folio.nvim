local api = vim.api
local paginate = require("folio.paginate")
local progress = require("folio.progress")
local M = {}
local sessions = {}
local group = api.nvim_create_augroup("FolioReader", { clear = true })

local window_options = { wrap = false, scrolloff = 0, sidescrolloff = 0, smoothscroll = false, foldenable = false, list = false, conceallevel = 0 }
local function attached(reader)
  return api.nvim_win_is_valid(reader.win) and api.nvim_win_get_buf(reader.win) == reader.buf
end

local function set_win(win, name, value)
  api.nvim_set_option_value(name, value, { scope = "local", win = win })
end

local function status(reader)
  if not reader.options.winbar or not attached(reader) then
    return
  end
  local chapter = reader.book.chapters[reader.chapter]
  local total = reader.layout.complete and #reader.layout.starts or "…"
  local at_end = not reader.pending and reader.chapter == #reader.book.chapters and reader.layout.complete
      and reader.page == #reader.layout.starts
  local percent = at_end and 100 or math.floor(100 * (chapter.start + reader.anchor) / math.max(1, reader.book.length))
  local page = reader.pending and "…" or reader.page
  local label = ("%s · %s · %s/%s · %d%%"):format(
    reader.book.title, chapter.title, page, total, percent)
  set_win(reader.win, "winbar", "%<" .. label:gsub("%c", " "):gsub("%%", "%%%%"))
end

local function geometry(reader)
  local info = vim.fn.getwininfo(reader.win)[1]
  local available = math.max(1, info.width - info.textoff)
  local padding = math.min(reader.options.padding, math.floor((available - 1) / 2))
  local width = available - 2 * padding
  if reader.options.max_width > 0 then
    width = math.min(width, reader.options.max_width)
  end
  return width, math.max(1, info.height), string.rep(" ", math.floor((available - width) / 2))
end

local function draw(reader, lines)
  local _, _, indent = geometry(reader)
  for index, line in ipairs(lines) do
    lines[index] = line ~= "" and indent .. line or ""
  end
  for index = #lines + 1, reader.layout.height do
    lines[index] = ""
  end
  vim.bo[reader.buf].modifiable = true
  api.nvim_buf_set_lines(reader.buf, 0, -1, false, lines)
  vim.bo[reader.buf].modifiable = false
  api.nvim_win_call(reader.win, function()
    vim.fn.winrestview({ lnum = 1, col = 0, topline = 1, leftcol = 0, skipcol = 0 })
  end)
  status(reader)
end

local function render(reader)
  draw(reader, paginate.page(reader.layout, reader.page))
end

local function save(reader)
  progress.save(reader.book.path, reader.chapter, reader.anchor)
end

-- Only page starts are retained. Yield between short indexing batches.
local function index_in_background(reader)
  local layout = reader.layout
  local function step()
    if reader.layout ~= layout or not attached(reader) then
      return
    end
    local deadline = vim.uv.hrtime() + 5e6
    repeat
      local pending = reader.pending
      if pending then
        local page = pending.last and #layout.starts or paginate.index(layout, pending.offset)
        if layout.complete or (not pending.last and page < #layout.starts) then
          reader.pending = nil
          reader.page = page
          reader.anchor = pending.last and layout.starts[page].offset or pending.offset
          render(reader)
          if pending.save then
            save(reader)
          end
        end
      end
      if layout.complete then
        status(reader)
        return
      end
      paginate.page(layout, #layout.starts)
    until vim.uv.hrtime() >= deadline
    vim.defer_fn(step, 1)
  end
  if not layout.complete or reader.pending then
    vim.defer_fn(step, 1)
  end
end

local function position(reader, chapter_index, offset, last, should_save)
  local width, height = geometry(reader)
  local chapter = reader.book.chapters[chapter_index]
  local final_offset = math.max(0, chapter.length - 1)
  offset = last and final_offset or math.max(0, math.min(offset, final_offset))
  reader.chapter, reader.anchor, reader.page = chapter_index, offset, 1
  reader.layout = paginate.new(chapter.text, width, height, reader.options.kinsoku)
  reader.pending = nil
  local first_page = paginate.page(reader.layout, 1)
  local at = paginate.index(reader.layout, offset)
  if reader.layout.complete or (not last and at < #reader.layout.starts) then
    reader.page = last and #reader.layout.starts or at
    if last then
      reader.anchor = reader.layout.starts[reader.page].offset
    end
    if reader.page == 1 then
      draw(reader, first_page)
    else
      render(reader)
    end
  else
    reader.pending = { offset = offset, last = last, save = should_save }
    draw(reader, {})
  end
  if should_save then
    save(reader)
  end
  index_in_background(reader)
end

local function refresh(reader)
  if not attached(reader) then
    return
  end
  local width, height = geometry(reader)
  if width ~= reader.layout.width or height ~= reader.layout.height then
    local pending = reader.pending
    position(reader, reader.chapter, reader.anchor, pending and pending.last, pending and pending.save)
  end
end

local function flip(reader, direction)
  refresh(reader)
  if reader.pending then
    return
  end
  local page = reader.page + direction
  local start = reader.layout.starts[page]
  if start then
    reader.page, reader.anchor = page, start.offset
    render(reader)
    save(reader)
  else
    local chapter = reader.chapter + direction
    if reader.book.chapters[chapter] then
      position(reader, chapter, 0, direction < 0, true)
    end
  end
end

function M.current()
  local reader = sessions[api.nvim_get_current_buf()]
  return reader and reader.win == api.nvim_get_current_win() and reader or nil
end

function M.toc(reader)
  vim.ui.select(reader.book.chapters, {
    prompt = reader.book.title .. " — Table of contents",
    format_item = function(chapter)
      return chapter.title
    end,
  }, function(_, index)
    if index and attached(reader) then
      position(reader, index, 0, false, true)
    end
  end)
end

function M.goto_percent(reader, percent)
  if percent == 100 then
    position(reader, #reader.book.chapters, 0, true, true)
    return
  end
  local offset = math.floor(reader.book.length * percent / 100)
  for index, chapter in ipairs(reader.book.chapters) do
    if offset < chapter.start + chapter.length or index == #reader.book.chapters then
      position(reader, index, offset - chapter.start, false, true)
      return
    end
  end
end

function M.close(reader)
  if not attached(reader) then
    return
  end
  if reader.origin and api.nvim_buf_is_valid(reader.origin) then
    api.nvim_win_set_buf(reader.win, reader.origin)
  else
    api.nvim_win_set_buf(reader.win, api.nvim_create_buf(true, false))
  end
end

local actions = {
  next_page = function(reader) flip(reader, 1) end,
  prev_page = function(reader) flip(reader, -1) end,
  next_chapter = function(reader)
    if reader.chapter < #reader.book.chapters then
      position(reader, reader.chapter + 1, 0, false, true)
    end
  end,
  prev_chapter = function(reader)
    if reader.chapter > 1 then
      position(reader, reader.chapter - 1, 0, false, true)
    end
  end,
  first = function(reader) position(reader, 1, 0, false, true) end,
  last = function(reader) M.goto_percent(reader, 100) end,
  toc = M.toc,
  close = M.close,
}

local function detach(reader)
  if reader.detached then
    return
  end
  reader.detached = true
  if api.nvim_win_is_valid(reader.win) then
    for key, value in pairs(reader.previous) do
      set_win(reader.win, key, value)
    end
  end
  save(reader)
  progress.flush()
end

function M.open(book, options, buffer, initial)
  local win, origin = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local old = sessions[origin]
  if old and not buffer then
    M.close(old)
    origin = api.nvim_get_current_buf()
  end
  local buf = buffer or api.nvim_create_buf(false, true)
  local reader = { book = book, options = options, win = win, buf = buf, previous = {} }
  if origin ~= buf then
    reader.origin = origin
  end
  sessions[buf] = reader
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].buflisted = false
  vim.bo[buf].swapfile = false
  vim.bo[buf].undolevels = -1
  vim.bo[buf].modified = false
  vim.bo[buf].modifiable = false
  if origin ~= buf then
    api.nvim_win_set_buf(win, buf)
  end
  vim.bo[buf].filetype = "folio"
  for key, value in pairs(window_options) do
    reader.previous[key] = api.nvim_get_option_value(key, { win = win, scope = "local" })
    set_win(win, key, value)
  end
  reader.previous.winbar = api.nvim_get_option_value("winbar", { win = win, scope = "local" })
  if options.winbar then
    set_win(win, "winbar", " ")
  end
  for action, keys in pairs(options.keys) do
    for _, key in ipairs(keys) do
      vim.keymap.set("n", key, function()
        if M.current() == reader then
          actions[action](reader)
        end
      end, { buffer = buf, desc = "Folio " .. action:gsub("_", " "), nowait = true, silent = true })
    end
  end
  local saved = initial or progress.get(book.path)
  local chapter, offset = 1, 0
  if type(saved) == "table" then
    if type(saved.chapter) == "number" and saved.chapter % 1 == 0 and book.chapters[saved.chapter] then
      chapter = saved.chapter
    end
    if type(saved.offset) == "number" and saved.offset % 1 == 0 then
      offset = saved.offset
    end
  end
  position(reader, chapter, offset)
  -- Number/status columns can settle after the first page has been drawn.
  vim.schedule(function() refresh(reader) end)
  return reader
end

api.nvim_create_autocmd({ "WinResized", "VimResized" }, {
  group = group,
  callback = function()
    for _, reader in pairs(sessions) do
      refresh(reader)
    end
  end,
})

api.nvim_create_autocmd("OptionSet", {
  group = group,
  pattern = { "number", "relativenumber", "numberwidth", "signcolumn", "foldcolumn", "statuscolumn", "winbar", "ambiwidth" },
  callback = function(event)
    vim.schedule(function()
      for _, reader in pairs(sessions) do
        if event.match == "ambiwidth" and attached(reader) then
          local pending = reader.pending
          position(reader, reader.chapter, reader.anchor, pending and pending.last, pending and pending.save)
        else
          refresh(reader)
        end
      end
    end)
  end,
})

api.nvim_create_autocmd("WinEnter", {
  group = group,
  callback = function()
    local win = api.nvim_get_current_win()
    local reader = sessions[api.nvim_get_current_buf()]
    if reader and reader.win ~= win then
      vim.schedule(function()
        if api.nvim_get_current_win() == win and api.nvim_get_current_buf() == reader.buf then
          for key, value in pairs(reader.previous) do
            set_win(win, key, value)
          end
          local buf = api.nvim_create_buf(false, true)
          api.nvim_win_set_buf(win, buf)
          local copy = M.open(reader.book, reader.options, buf, { chapter = reader.chapter, offset = reader.anchor })
          copy.origin = reader.origin
        end
      end)
    end
  end,
})

api.nvim_create_autocmd("BufWipeout", {
  group = group,
  callback = function(event)
    local reader = sessions[event.buf]
    if reader then
      detach(reader)
      sessions[event.buf] = nil
    end
  end,
})

api.nvim_create_autocmd("WinClosed", {
  group = group,
  callback = function(event)
    local win = tonumber(event.match)
    for _, reader in pairs(sessions) do
      if reader.win == win then
        detach(reader)
      end
    end
  end,
})

api.nvim_create_autocmd("VimLeavePre", {
  group = group,
  callback = function()
    for _, reader in pairs(sessions) do
      if attached(reader) then
        save(reader)
      end
    end
    progress.flush()
  end,
})

return M
