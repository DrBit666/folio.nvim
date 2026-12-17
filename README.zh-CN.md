# folio.nvim

在 Neovim 窗口中读电子书。Folio 按窗口可用宽度折行，每次显示一页。调整窗口大小时，Folio 会围绕当前阅读位置重新分页。

## 安装和打开

已在 Neovim 0.12.2 上验证。可以用插件管理器安装，或在插件加载前把本地仓库加入运行时路径。

```lua
vim.opt.runtimepath:prepend("/path/to/folio.nvim")
```

如果是在已启动的 Neovim 中添加运行时路径，再执行 `:runtime plugin/folio.lua`。无需调用 `setup()`。

```vim
:Folio ~/books/book.epub
```

直接运行 `:Folio` 会读取当前缓冲区对应的磁盘文件。`:FolioToc` 打开目录，`:FolioGoto 42.5` 跳到全书的 42.5%，`:FolioClose` 关闭阅读器。

## 格式

| 格式 | 说明 |
| --- | --- |
| TXT | 优先使用 UTF-8，必要时尝试 GB18030。识别常见中文章、回、节和英文 `Chapter` 标题。 |
| Markdown | 按 `#` 标题分章，以文本显示 Markdown 源内容。 |
| EPUB | 依赖 `unzip`，按 OPF spine 阅读，使用 EPUB 3 导航或 EPUB 2 NCX 的标题和片段锚点。目录缺失或同一节内有多处未列入目录的标题时，按 TXT 的规则分章。 |
| FB2 | 按文档顺序读取 XML 章节和嵌套章节。 |
| HTML、HTM | 提取纯文本、段落和常见命名及数字实体。 |
| MOBI、AZW、AZW3 | 需要 PATH 上的 Calibre `ebook-convert`。有 `ebook-meta` 时用它读取书名。 |
| PDF | 需要 PATH 上的 Poppler `pdftotext`。有 `pdfinfo` 时用它读取书名。按阅读顺序提取文字。扫描件需要先做 OCR。 |
| DOCX、ODT、RTF、RST、Org | 需要 PATH 上的 `pandoc`。 |

转换后的正文和读取到的书名按绝对路径、修改时间和大小缓存到 `stdpath('cache')/folio`。没有书名时显示文件名。阅读进度的章节和 Unicode 码点偏移保存在 `stdpath('data')/folio/progress.json`。

## 默认快捷键

| 操作 | 按键 |
| --- | --- |
| 下一页 | 空格、PageDown、`l`、右方向键、`J`、Ctrl-f |
| 上一页 | Backspace、PageUp、`h`、左方向键、`K`、Ctrl-b |
| 下一章、上一章 | `]]`、`[[` |
| 目录 | `t` |
| 全书首页、末页 | `gg`、`G` |
| 关闭 | `q` |

在章节起止处继续翻页会自动进入相邻章节。

## 配置

```lua
require("folio").setup({
  auto_open = true,  -- 自动接管 EPUB、FB2、MOBI、AZW、AZW3、PDF、DOCX、ODT、RTF
  winbar = true,
  max_width = 90,    -- 正文最大列数，0 表示使用可用宽度
  padding = 2,       -- 空间足够时，正文两侧各至少留两列
  kinsoku = true,    -- 尽量避免常见中文标点出现在折行行首
  keys = {
    next_page = { "<Space>", "n" },
    prev_page = "p",
    toc = false,     -- 禁用快捷键，:FolioToc 仍可使用
  },
})
```

`auto_open` 默认关闭。TXT 和 Markdown 始终通过 `:Folio` 打开。省略的快捷键保留默认值，配置在打开阅读器时生效。

Folio 是纯文本阅读器。图片、CSS、固定版式 EPUB、DRM 和 OCR 超出当前范围。HTML 解析面向常见电子书标记。窗口窄到容不下单个字符时，该字符会以占位符显示。winbar 显示省略号时，当前章节的总页数仍在计算。跳转到长章节深处或在该处调整窗口时，定位可能有短暂延迟。

运行 `make test` 执行 headless 测试，运行 `make benchmark` 测量自动生成的 10 MiB 中英混排 TXT。EPUB 测试需要 `zip` 和 `unzip`。生成帮助标签后可查看 `:help folio`。

MIT © 2026 DrBit666

[English](README.md)
