local helpers = dofile("tests/helpers.lua")
local paginate = require("folio.paginate")
local api = vim.api
local tests, failed = 0, 0
local function eq(actual, expected)
  assert(vim.deep_equal(actual, expected),
    ("expected %s, got %s"):format(vim.inspect(expected), vim.inspect(actual)))
end

local function test(name, body)
  tests = tests + 1
  local ok, err = xpcall(body, debug.traceback)
  if not ok then
    failed = failed + 1
  end
  io.stdout:write((ok and "PASS " or "FAIL ") .. name .. "\n")
  if not ok then
    io.stdout:write(err .. "\n")
  end
end

local function wait_for(predicate)
  assert(vim.wait(3000, predicate, 5), "timed out")
end

local function current()
  return assert(require("folio.reader").current(), "expected an open Folio reader")
end

test("mixed-width wrapping, page height, code point offsets", function()
  local text = "Hello world 中文标点，下一行。English words and tabs\tgo here.\n\n合成 é and emoji 🙂"
  for width = 1, 20 do
    local layout = paginate.new(text, width, 3, true)
    local index = 1
    while not layout.complete do
      local start = layout.starts[index]
      eq(start.offset, vim.str_utfindex(text:sub(1, start.byte - 1), "utf-32"))
      local lines = paginate.page(layout, index)
      assert(#lines <= 3)
      for _, line in ipairs(lines) do
        assert(vim.fn.strdisplaywidth(line) <= width, vim.inspect(line))
      end
      index = index + 1
    end
    eq(paginate.page(paginate.new("hello world", 8, 2, true), 1), { "hello", "world" })
  end
  eq(paginate.page(paginate.new("文字，下一行", 4, 10, true), 1), { "文", "字，", "下一", "行" })
  eq(paginate.page(paginate.new("a\nb", 2, 1, true), 1), { "a" })
end)

test("TXT chapter headings and GB18030 fallback", function()
  local book = require("folio.book").load(helpers.file("chapters.txt",
    "序言\n第一章 开始\n正文\n第１２章 全角标号\n第12回 继续\nChapter IV: End\nFin"))
  eq(vim.tbl_map(function(chapter) return chapter.title end, book.chapters),
    { "Preface", "第一章 开始", "第１２章 全角标号", "第12回 继续", "Chapter IV: End" })
  -- GB18030 includes a four-byte sequence for this supplementary-plane character.
  local original = "第一节 开始\n中文𠀀"
  local legacy = ("b5dad2bbbdda20bfaacabc0ad6d0cec495328236"):gsub("%x%x", function(byte) return string.char(tonumber(byte, 16)) end)
  local decoded = require("folio.book").load(helpers.file("legacy.txt", legacy))
  eq(decoded.chapters[1].title, "第一节 开始")
  eq(decoded.chapters[1].text, original)
end)

test("Markdown headings and fenced blocks", function()
  local book = require("folio.book").load(helpers.file("sample.md",
    "# First ###\n```lua\n# code\n```\n## Second\nbody"))
  eq(#book.chapters, 2)
  eq(book.chapters[1].title, "First")
  eq(book.chapters[2].title, "Second")
end)

test("HTML extraction, whitespace and entities", function()
  local book = require("folio.book").load(helpers.file("sample.html",
    '<html><head><title>A &amp; B</title><style>secret</style></head><body>'
      .. '<p>One <em>two</em>&nbsp;&mdash; &#x4E2D;&#25991;.</p>'
      .. '<script>if (a < b) alert("hidden");</script><p>Last<br>line.</p></body></html>'))
  eq(book.title, "A & B")
  eq(book.chapters[1].text, "One two — 中文.\n\nLast\nline.")
end)

test("nested FB2 sections preserve source order", function()
  local book = require("folio.book").load(helpers.file("sample.fb2",
    '<FictionBook xmlns="urn:fb2"><description><title-info><book-title>Fables</book-title>'
      .. '</title-info></description><body><section><title><p>Outer</p></title><p>Before</p>'
      .. '<section><title><p>Inner</p></title><p>Middle</p></section><p>After</p>'
      .. '</section></body></FictionBook>'))
  eq(book.title, "Fables")
  eq(#book.chapters, 3)
  eq(book.chapters[2].title, "Inner")
  eq(book.chapters[3].text, "After")
end)

local container = [[<container><rootfiles><rootfile full-path="OPS/book.opf"/></rootfiles></container>]]
local epub
test("EPUB 3 uses OPF spine, navigation fragments and URI resolution", function()
  epub = helpers.epub("sample", {
    ["META-INF/container.xml"] = container,
    ["OPS/book.opf"] = [[<package><metadata><dc:title>Archive &amp; Title</dc:title></metadata>
      <manifest><item id="a" href="one%20book.xhtml"/><item id="b" href="two.xhtml"/>
      <item id="nav" href="nav/toc.xhtml" properties="nav"/></manifest>
      <spine><itemref idref="b"/><itemref idref="a"/></spine></package>]],
    ["OPS/nav/toc.xhtml"] = [[<html><body><nav epub:type="toc"><ol><li><a href="../one%20book.xhtml">One</a></li>
      <li><a href="../two.xhtml#start">Two</a></li><li><a href="../two.xhtml#tail">Tail</a></li></ol></nav></body></html>]],
    ["OPS/one book.xhtml"] = [[<html><head><title>Unused</title></head><body><p>Contents &lt;1&gt;</p></body></html>]],
    ["OPS/two.xhtml"] = [[<html><body><h1 id="start">Start</h1><p>Text.</p>
      <p>第一回 引文</p><p>Chapter II quotation</p><h2 id="tail">Extra</h2><p>End.</p></body></html>]],
  })
  local book = require("folio.book").load(epub)
  eq(book.title, "Archive & Title")
  eq(vim.tbl_map(function(chapter) return chapter.title end, book.chapters), { "Two", "Tail", "One" })
  eq(book.chapters[1].text, "Start\n\nText.\n\n第一回 引文\n\nChapter II quotation")
  eq(book.chapters[3].text, "Contents <1>")
end)

test("EPUB splits paragraph headings when navigation only covers the footer", function()
  local path = helpers.epub("sparse", {
    ["META-INF/container.xml"] = container,
    ["OPS/book.opf"] = [[<package><manifest><item id="nav" href="toc.xhtml" properties="nav"/>
      <item id="first" href="first.xhtml"/><item id="second" href="second.xhtml"/>
      <item id="footer" href="footer.xhtml"/></manifest>
      <spine><itemref idref="first"/><itemref idref="second"/><itemref idref="footer"/></spine></package>]],
    ["OPS/toc.xhtml"] = [[<nav epub:type="toc"><a href="footer.xhtml#license">License</a></nav>]],
    ["OPS/first.xhtml"] = [[<html><body>
      <p>第一回 開始</p><p>正文。</p><p>第二回 途中</p><p>正文。</p>
      <p>第三回 未完</p><p>前半。</p></body></html>]],
    ["OPS/second.xhtml"] = [[<html><body>
      <p>後半。</p><p>第四回 山中</p><p>正文。</p><p>第五回 城中</p><p>正文。</p>
      <p>第六回 結尾</p><p>正文。</p></body></html>]],
    ["OPS/footer.xhtml"] = [[<html><body><p id="license">License text.</p></body></html>]],
  })
  local book = require("folio.book").load(path)
  eq(vim.tbl_map(function(chapter) return chapter.title end, book.chapters),
    { "第一回 開始", "第二回 途中", "第三回 未完", "第四回 山中", "第五回 城中", "第六回 結尾", "License" })
  eq(book.chapters[3].text, "第三回 未完\n\n前半。\n\n後半。")
end)

test("EPUB without navigation recognizes even one text heading", function()
  local path = helpers.epub("no-toc", {
    ["META-INF/container.xml"] = container,
    ["OPS/book.opf"] = [[<package><manifest><item id="body" href="body.xhtml"/></manifest>
      <spine><itemref idref="body"/></spine></package>]],
    ["OPS/body.xhtml"] = [[<html><head><title>Front matter</title></head><body>
      <p>Intro.</p><p>Chapter I Full heading</p><p>Text.</p></body></html>]],
  })
  local book = require("folio.book").load(path)
  eq(vim.tbl_map(function(chapter) return chapter.title end, book.chapters),
    { "Front matter", "Chapter I Full heading" })
end)

test("EPUB 2 NCX supplies chapter titles", function()
  local path = helpers.epub("legacy", {
    ["META-INF/container.xml"] = container,
    ["OPS/book.opf"] = [[<package><manifest><item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
      <item id="body" href="body.xhtml"/></manifest><spine toc="ncx"><itemref idref="body"/></spine></package>]],
    ["OPS/toc.ncx"] = [[<ncx><navMap><navPoint><navLabel><text>From NCX</text></navLabel>
      <content src="body.xhtml"/></navPoint></navMap></ncx>]],
    ["OPS/body.xhtml"] = [[<html><body><p>Text.</p></body></html>]],
  })
  eq(require("folio.book").load(path).chapters[1].title, "From NCX")
end)

test("command, actual window geometry, resize and durable progress", function()
  local path = helpers.file("reading with spaces.txt",
    "Chapter 1\n" .. string.rep("中文 and some English words for testing the layout.\n", 200)
      .. "\nChapter 2\nFinal chapter.")
  vim.cmd("Folio " .. vim.fn.fnameescape(path))
  local reader = current()
  eq(vim.bo.filetype, "folio")
  eq(vim.bo.modifiable, false)
  eq(vim.bo.buftype, "nofile")
  vim.wo.number = true
  vim.wo.signcolumn = "yes"
  vim.cmd("FolioGoto 45")
  wait_for(function() return not reader.pending end)
  assert(reader.page > 1)
  local anchor = reader.anchor
  vim.cmd("belowright new")
  local split = api.nvim_get_current_win()
  api.nvim_set_current_win(reader.win)
  api.nvim_win_set_height(reader.win, 7)
  api.nvim_exec_autocmds("WinResized", {})
  wait_for(function() return not reader.pending end)
  eq(reader.anchor, anchor)
  local starts = reader.layout.starts
  assert(starts[reader.page].offset <= anchor)
  assert(not starts[reader.page + 1] or starts[reader.page + 1].offset > anchor)
  local info = vim.fn.getwininfo(reader.win)[1]
  eq(api.nvim_buf_line_count(reader.buf), info.height)
  eq(info.height, api.nvim_win_get_height(reader.win) - 1)
  for _, line in ipairs(api.nvim_buf_get_lines(reader.buf, 0, -1, false)) do
    assert(vim.fn.strdisplaywidth(line) <= info.width - info.textoff)
  end
  vim.cmd("FolioClose")
  local file = assert(io.open(vim.fn.stdpath("data") .. "/folio/progress.json"))
  local saved = vim.json.decode(file:read("*a"))
  file:close()
  eq(saved[path], { chapter = 1, offset = anchor })
  vim.cmd("Folio " .. vim.fn.fnameescape(path))
  reader = current()
  wait_for(function() return not reader.pending end)
  eq(reader.anchor, anchor)
  local evaluate = api.nvim_eval_statusline(vim.wo.winbar, { winid = reader.win, use_winbar = true })
  assert(evaluate.str:find("Chapter 1", 1, true))
  vim.cmd.FolioClose()
  api.nvim_win_close(split, true)
end)

test("cross-chapter mappings and first/last commands", function()
  local path = helpers.file("cross.txt", "第一章\nStart.\n第二章\nFinish.")
  local reader = require("folio").open(path)
  helpers.keys("<Space>")
  eq(reader.chapter, 2)
  helpers.keys("<BS>")
  eq(reader.chapter, 1)
  helpers.keys("G")
  eq(reader.chapter, 2)
  helpers.keys("gg")
  eq(reader.chapter, 1)
  helpers.keys("q")
  eq(require("folio.reader").current(), nil)
end)

test("auto-open takes EPUB from zip.vim and leaves TXT alone", function()
  require("folio").setup({ auto_open = true, winbar = false, keys = { next_page = "n", prev_page = false } })
  vim.cmd.runtime("plugin/zipPlugin.vim")
  vim.cmd.edit(vim.fn.fnameescape(epub))
  local reader = current()
  eq(reader.book.title, "Archive & Title")
  for _, mapping in ipairs(api.nvim_buf_get_keymap(reader.buf, "n")) do
    assert(mapping.lhs ~= "l" and mapping.lhs ~= "h")
  end
  helpers.keys("n")
  eq(reader.chapter, 2)
  vim.cmd.FolioClose()
  vim.cmd.edit(vim.fn.fnameescape(helpers.file("normal.txt", "ordinary buffer")))
  eq(vim.bo.buftype, "")
  require("folio").setup()
  assert(#api.nvim_get_autocmds({ group = "zip", event = "BufReadCmd", pattern = "*.epub" }) > 0)
end)

test("a duplicated split has independent page geometry and navigation", function()
  local reader = require("folio").open(helpers.file("duplicate.txt", string.rep("Readable text. ", 900)))
  vim.cmd.vsplit()
  local split = api.nvim_get_current_win()
  wait_for(function() return require("folio.reader").current() ~= nil end)
  local copy = current()
  assert(copy.buf ~= reader.buf)
  helpers.keys("<Space>")
  eq(copy.page, 2)
  eq(reader.page, 1)
  vim.cmd.FolioClose()
  api.nvim_win_close(split, true)
  vim.cmd.FolioClose()
end)

test("external conversion uses argv and caches until the source changes", function()
  local converter = helpers.file("bin/pandoc", [[#!/bin/sh
[ "$1" = "-t" ] && [ "$2" = "plain" ] && [ "$4" = "-o" ] || exit 2
printf 'Chapter 1\nConverted document.\n' > "$5"
]])
  assert(vim.uv.fs_chmod(converter, 448))
  local previous = vim.env.PATH
  local ok, err = xpcall(function()
    vim.env.PATH = vim.fs.dirname(converter) .. ":" .. previous
    local path = helpers.file("book with 'quotes'.docx", "source")
    local book = require("folio.book")
    eq(book.load(path).chapters[1].text, "Chapter 1\nConverted document.")
    vim.env.PATH = vim.fs.dirname(converter)
    assert(vim.uv.fs_unlink(converter))
    eq(book.load(path).chapters[1].text, "Chapter 1\nConverted document.")
    helpers.file("book with 'quotes'.docx", "changed source")
    local converted, message = pcall(book.load, path)
    eq(converted, false)
    assert(tostring(message):find("requires pandoc", 1, true))
  end, debug.traceback)
  vim.env.PATH = previous
  assert(ok, err)
end)

test("Calibre title metadata survives cache hits and falls back when unavailable", function()
  local converter = helpers.file("calibre/ebook-convert", [[#!/bin/sh
[ "$#" -eq 2 ] && [ -f "$1" ] || exit 2
printf 'Chapter 1\nConverted book.\n' > "$2"
]])
  local metadata = helpers.file("calibre/ebook-meta", [[#!/bin/sh
[ "$#" -eq 1 ] && [ -f "$1" ] || exit 2
case "$1" in
  *named.mobi) printf 'Title               :   西遊記  \nAuthor(s)           : Example\n' ;;
  *blank.azw) printf 'Title               :   \nAuthor(s)           : Example\n' ;;
  *) exit 1 ;;
esac
]])
  assert(vim.uv.fs_chmod(converter, 448))
  assert(vim.uv.fs_chmod(metadata, 448))
  local previous = vim.env.PATH
  local ok, err = xpcall(function()
    vim.env.PATH = vim.fs.dirname(converter)
    local book = require("folio.book")
    local named = helpers.file("book with 'quotes' named.mobi", "source")
    local blank = helpers.file("blank.azw", "source")
    eq(book.load(named).title, "西遊記")
    eq(book.load(blank).title, "blank.azw")
    eq(book.load(helpers.file("failed.azw3", "source")).title, "failed.azw3")
    assert(vim.uv.fs_unlink(metadata))
    eq(book.load(helpers.file("missing.azw3", "source")).title, "missing.azw3")
    assert(vim.uv.fs_unlink(converter))
    eq(book.load(named).title, "西遊記")
    eq(book.load(named).chapters[1].text, "Chapter 1\nConverted book.")
    eq(book.load(blank).title, "blank.azw")
  end, debug.traceback)
  vim.env.PATH = previous
  assert(ok, err)
end)

test("PDF reads and caches the pdfinfo title", function()
  local converter = helpers.file("poppler/pdftotext", [[#!/bin/sh
[ "$1" = "-enc" ] && [ "$2" = "UTF-8" ] && [ "$3" = "-nopgbrk" ] && [ -f "$4" ] || exit 2
printf 'PDF text.\n' > "$5"
]])
  local metadata = helpers.file("poppler/pdfinfo", [[#!/bin/sh
[ "$#" -eq 1 ] && [ -f "$1" ] || exit 2
printf 'Title:          PDF title\nPages:          1\n'
]])
  assert(vim.uv.fs_chmod(converter, 448))
  assert(vim.uv.fs_chmod(metadata, 448))
  local previous = vim.env.PATH
  local ok, err = xpcall(function()
    vim.env.PATH = vim.fs.dirname(converter)
    local book = require("folio.book")
    local path = helpers.file("PDF with spaces.pdf", "source")
    eq(book.load(path).title, "PDF title")
    assert(vim.uv.fs_unlink(metadata))
    eq(book.load(helpers.file("no PDF metadata.pdf", "source")).title, "no PDF metadata.pdf")
    assert(vim.uv.fs_unlink(converter))
    eq(book.load(path).title, "PDF title")
  end, debug.traceback)
  vim.env.PATH = previous
  assert(ok, err)
end)

helpers.cleanup()
io.stdout:write(("%d passed, %d failed\n"):format(tests - failed, failed))
vim.cmd(failed == 0 and "qa!" or "cquit 1")
