# folio.nvim

Read ebooks in a Neovim window. Folio wraps text to the available columns and displays one page at a time. Resize the window and the page reflows around your reading position.

## Install

Tested on Neovim 0.12.2. Add the checkout to your runtime path or install it with a plugin manager. For a local checkout:

```lua
vim.opt.runtimepath:prepend("/path/to/folio.nvim")
```

Add that line before Neovim loads runtime plugins. If you add the checkout in an already running instance, run `:runtime plugin/folio.lua`. No setup call is required.

```vim
:Folio ~/books/book.epub
```

Run `:Folio` with no argument to read the file of the current buffer. Folio reads from disk. In a reader, `:FolioToc` opens the chapter picker, `:FolioGoto 42.5` jumps to a percentage, and `:FolioClose` closes the reader.

## Formats

| Format | Reader |
| --- | --- |
| TXT | UTF-8, with GB18030 fallback. Recognizes common Chinese chapter headings and English `Chapter` headings. |
| Markdown | Splits at ATX headings and shows Markdown as text. |
| EPUB | Uses `unzip`, follows the OPF spine, and reads titles and fragment anchors from EPUB 3 navigation or EPUB 2 NCX. Uses TXT heading rules when the table of contents is missing or leaves several headings in one section. |
| FB2 | Reads XML sections and nested sections in document order. |
| HTML, HTM | Extracts plain text with paragraph breaks and common named and numeric entities. |
| MOBI, AZW, AZW3 | Requires Calibre's `ebook-convert` on PATH. Uses `ebook-meta` for the title when available. |
| PDF | Requires Poppler's `pdftotext` on PATH. Uses `pdfinfo` for the title when available. Extracts text in reading order without fixed page layout. Scanned documents require OCR outside Folio. |
| DOCX, ODT, RTF, RST, Org | Requires `pandoc` on PATH. |

Folio caches converted text and any metadata title under `stdpath('cache')/folio` by absolute path, modification time, and size. If no title is available, Folio displays the filename. Folio saves chapter and Unicode code point offsets to `stdpath('data')/folio/progress.json`.

## Keys

| Action | Default keys |
| --- | --- |
| Next page | Space, PageDown, `l`, Right, `J`, Ctrl-f |
| Previous page | Backspace, PageUp, `h`, Left, `K`, Ctrl-b |
| Next / previous chapter | `]]` / `[[` |
| Table of contents | `t` |
| First / last page of the book | `gg` / `G` |
| Close | `q` |

Turning a page at a chapter boundary continues into the adjacent chapter.

## Configuration

```lua
require("folio").setup({
  auto_open = true,  -- EPUB, FB2, MOBI, AZW, AZW3, PDF, DOCX, ODT and RTF
  winbar = true,
  max_width = 90,   -- Text columns. Use 0 to use the available width.
  padding = 2,      -- Minimum side padding when space permits.
  kinsoku = true,   -- Keep common CJK punctuation off the start of wrapped lines.
  keys = {
    next_page = { "<Space>", "n" },
    prev_page = "p",
    toc = false,    -- Disable the mapping. :FolioToc remains available.
  },
})
```

The default for `auto_open` is `false`. TXT and Markdown always use `:Folio`. Omitted keys retain their defaults. Configuration applies when opening a reader.

## Rendering and limits

Folio provides a plain-text reading view. Images, CSS, fixed-layout EPUB, DRM, and OCR are outside its scope. The HTML reader handles common book markup and entities. Browser-level HTML parsing and arbitrary legacy encodings are outside its scope. Very narrow windows display a placeholder for characters wider than the available text area.

The current chapter indexes in short background batches. An ellipsis in the winbar means the page count is still being calculated. A jump or reflow deep into a chapter can take a moment while Folio reaches the requested position. Opening a file still reads and parses the source up front, and external converters run before the first page is available.

Run `make test` for the headless suite and `make benchmark` for the generated 10 MiB mixed-language TXT benchmark. The EPUB tests require `zip` and `unzip`.

See `:help folio` after your plugin manager generates help tags, or run `:helptags /path/to/folio.nvim/doc`.

MIT © 2026 DrBit666

[简体中文](README.zh-CN.md)
