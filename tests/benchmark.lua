local helpers = dofile("tests/helpers.lua")
local target = 10 * 1024 * 1024
local line = "中文电子书分页测试。Neovim wraps English words while keeping CJK punctuation with the text.\n"
local body = string.rep(line, math.ceil(target / #line))
local path = helpers.file("benchmark.txt", body)
local bytes = #body
body = nil
collectgarbage("collect")

local start = vim.uv.hrtime()
local reader = require("folio").open(path)
local first = (vim.uv.hrtime() - start) / 1e6
local first_lines = vim.api.nvim_buf_line_count(reader.buf)
local pages = #reader.layout.starts
assert(vim.wait(30000, function() return reader.layout.complete end, 5), "indexing timed out")
local total = (vim.uv.hrtime() - start) / 1e6
local times = {}
for index = 1, 100 do
  local before = vim.uv.hrtime()
  helpers.keys("<Space>")
  times[index] = (vim.uv.hrtime() - before) / 1e6
end
table.sort(times)
assert(reader.page == 101)
io.stdout:write(("input=%d bytes, chapters=%d, first_page=%.1f ms, rows=%d, starts_at_open=%d\n")
  :format(bytes, #reader.book.chapters, first, first_lines, pages))
io.stdout:write(("complete_index=%.1f ms, pages=%d, next_page_median=%.3f ms, next_page_p95=%.3f ms\n")
  :format(total, #reader.layout.starts, times[50], times[95]))
vim.cmd.FolioClose()
helpers.cleanup()
vim.cmd.qa()
