# mdlens.nvim

A lightweight, zero-dependency in-place Markdown renderer for Neovim powered by Neovim's built-in Tree-sitter (`markdown` + `markdown_inline`) and extmarks.

`mdlens.nvim` renders Markdown directly inside your editable buffer — no browser preview, no external binaries, and no colorscheme lock-in. Moving the cursor onto any line (in Normal or Insert mode) automatically reveals the raw Markdown source for effortless editing.

## Features

- **Headings (`#`–`######`)**: Full-line heading highlights with clean level markers (`▌`, `▎`, `▪`, …), concealing raw `#` prefixes off the cursor line.
- **Emphasis & Links**: `**bold**`, `*italic*`, `~~strikethrough~~`, `` `inline code` ``, and `[text](url)` rendered via Neovim's native `markdown_inline` Tree-sitter queries and `conceallevel = 2`.
- **Lists & Checkboxes**: Nested bullets (`•`, `◦`, `▪`) and task checkboxes (`☐` / `☑`).
- **Blockquotes & Horizontal Rules**: Vertical quote bars (`▎`) and full-width horizontal rules (`─`).
- **Fenced Code Blocks**: Tinted code-block background, language badge header above the code body, and native Tree-sitter syntax highlighting for injected languages.
- **Pipe Tables**: Highlighted header row, box-drawing `│` column borders, and `├───┼───┤` delimiter lines.
- **Raw Source While Editing**: `concealcursor = ''` + cursor-line extmark skipping reveals raw syntax on the active line automatically, plus `:MdLens` to toggle the entire buffer between rendered and raw views.
- **Theme-Agnostic**: All `MdLens*` highlight groups use `default = true` links to standard Neovim / Tree-sitter highlight groups so both light and dark colorschemes work out of the box.

## Requirements

- **Neovim >= 0.12** (bundles the `markdown` and `markdown_inline` Tree-sitter parsers and queries by default; earlier 0.10/0.11 versions require both parsers to be installed separately).
- A terminal font with basic Unicode box-drawing and geometric shapes (most modern monospace fonts work without needing a Nerd Font).

## Installation

### Native `vim.pack` (Neovim 0.12+)

```lua
vim.pack.add { 'https://github.com/imhimansu28/mdlens.nvim' }
require('mdlens').setup()
```

### `lazy.nvim`

```lua
{
  'imhimansu28/mdlens.nvim',
  ft = { 'markdown' },
  opts = {},
}
```

### Local Development / Manual `runtimepath`

```lua
vim.opt.runtimepath:prepend '/path/to/mdlens.nvim'
require('mdlens').setup()
```

## Configuration

All options are optional. Defaults:

```lua
require('mdlens').setup {
  enabled = true,
  filetypes = { 'markdown' },
  conceallevel = 2,
  concealcursor = '', -- Empty reveals raw Markdown on the cursor line in Normal and Insert modes.
  command = 'MdLens', -- Set to false to skip creating a user command.
  keymap = false, -- Optional buffer-local toggle keymap, e.g. '<leader>tm'.
  heading_markers = { '▌ ', '▎ ', '▪ ', '▫ ', '· ', '· ' },
  bullets = { '•', '◦', '▪' },
  checkbox = { unchecked = '☐ ', checked = '☑ ' },
  quote = '▎',
  rule_char = '─',
}
```

### Highlight Groups

Override any group in your config or colorscheme (all defaults are defined with `default = true`):

`MdLensH1`..`MdLensH6`, `MdLensCodeBlock`, `MdLensCodeLang`, `MdLensBullet`, `MdLensTodoUnchecked`, `MdLensTodoChecked`, `MdLensQuote`, `MdLensRule`, `MdLensTableHead`, `MdLensTableBorder`.

## Usage

- Open any Markdown file — rendering activates automatically.
- Move the cursor onto any line (Normal or Insert mode) to edit its raw Markdown directly.
- Commands:
  - `:MdLens` / `:MdLens toggle` — Toggle rendered vs raw view for the current buffer.
  - `:MdLens disable` — Show full raw Markdown.
  - `:MdLens enable` — Re-enable in-place rendering.
- Lua API: `require('mdlens').toggle()`, `.enable()`, `.disable()`, `.render()`, `.is_enabled()`.

## Running Tests

Run the standalone headless test suite in a clean Neovim environment (`-u NONE`):

```sh
nvim --headless -u NONE -c 'set rtp^=.' -l tests/mdlens_spec.lua
```

## Limitations

- **Terminal cell height**: Terminal Neovim uses a single font size, so headings cannot be scaled larger than body text (distinguished by highlight groups and level markers instead).
- **Table alignment**: Pipe borders are overlaid in place without modifying buffer text, so columns with uneven raw widths are not auto-padded visually.
- **Fenced code highlighting**: Syntax highlighting inside fenced code blocks depends on the inner language's Tree-sitter parser being installed.
- **Not rendered**: Inline images, LaTeX math, raw HTML blocks, and Setext (`===` / `---` underline) headings.

## License

MIT License; see LICENSE.
