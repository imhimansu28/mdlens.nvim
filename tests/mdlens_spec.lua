-- Standalone headless tests for mdlens.nvim (run with: nvim --headless -u NONE -c 'set rtp^=.' -l tests/mdlens_spec.lua).

local passed, failed = 0, 0

local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
    print('PASS: ' .. name)
  else
    failed = failed + 1
    print('FAIL: ' .. name .. ' -> ' .. tostring(err))
  end
end

local function make_md_buf(lines, ft)
  vim.cmd 'enew!'
  local buf = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].filetype = ft or 'markdown'
  return buf
end

local mdlens = require 'mdlens'

test('setup creates highlights, autocmds, and :MdLens command', function()
  mdlens.setup { keymap = '<leader>tm' }
  assert(vim.fn.exists ':MdLens' == 2, ':MdLens command should exist')
  local hl = vim.api.nvim_get_hl(0, { name = 'MdLensH1' })
  assert(hl and next(hl) ~= nil, 'MdLensH1 highlight should be defined')
end)

test('auto-renders markdown with conceallevel=2, empty concealcursor, and editable buffer', function()
  local buf = make_md_buf {
    '# Heading 1',
    '## Heading 2',
    'Some **bold**, *italic*, ~~strike~~, `code`, and [link](https://example.com).',
    '- Item one',
    '  - Nested item',
    '- [ ] Todo unchecked',
    '- [x] Todo checked',
    '> A blockquote',
    '---',
    '```lua',
    'local x = 1',
    '```',
    '| Col A | Col B |',
    '|---|---|',
    '| 1 | 2 |',
  }

  assert(vim.wo.conceallevel == 2, 'conceallevel should be 2')
  assert(vim.wo.concealcursor == '', 'concealcursor should be empty')
  assert(vim.bo[buf].modifiable == true, 'buffer must remain editable')
  assert(mdlens.is_enabled(buf) == true, 'should be enabled')

  local ns = vim.api.nvim_get_namespaces()['mdlens']
  assert(ns, 'mdlens namespace should exist')

  -- Cursor on row 1 (0-indexed 0: Heading 1) should keep raw `#`; row 1 (Heading 2) should conceal `##`.
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  mdlens.render(buf)
  local row0 = vim.api.nvim_buf_get_extmarks(buf, ns, { 0, 0 }, { 0, -1 }, { details = true })
  local row1 = vim.api.nvim_buf_get_extmarks(buf, ns, { 1, 0 }, { 1, -1 }, { details = true })
  assert(#row0 == 1 and row0[1][4].conceal == nil, 'cursor heading row should not conceal #')
  assert(#row1 == 2 and row1[2][4].conceal == '', 'non-cursor heading row should conceal ##')

  -- Verify checkboxes, code block language header, and table delimiter extmarks exist.
  local all = vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
  local has_unchecked, has_checked, has_lang, has_table_delim = false, false, false, false
  for _, mark in ipairs(all) do
    local d = mark[4]
    if d.virt_text and d.virt_text[1] then
      local txt = d.virt_text[1][1]
      if txt == '☐ ' then
        has_unchecked = true
      elseif txt == '☑ ' then
        has_checked = true
      elseif txt:find('├', 1, true) and txt:find('┼', 1, true) and txt:find('┤', 1, true) then
        has_table_delim = true
      end
    end
    if d.virt_lines and d.virt_lines[1] and d.virt_lines[1][1] and d.virt_lines[1][1][1] == ' lua ' then
      has_lang = true
    end
  end
  assert(has_unchecked, 'expected unchecked checkbox extmark')
  assert(has_checked, 'expected checked checkbox extmark')
  assert(has_lang, 'expected fenced code language header virt_line')
  assert(has_table_delim, 'expected box-drawing table delimiter extmark')
end)

test('cursor movement reveals raw list/table line and hides previous line', function()
  local buf = make_md_buf { '- First item', '- Second item' }
  local ns = vim.api.nvim_get_namespaces()['mdlens']

  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  mdlens.render(buf)
  assert(#vim.api.nvim_buf_get_extmarks(buf, ns, { 0, 0 }, { 0, -1 }, {}) == 0, 'row 0 should be raw on cursor')
  assert(#vim.api.nvim_buf_get_extmarks(buf, ns, { 1, 0 }, { 1, -1 }, {}) == 1, 'row 1 should render bullet')

  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  mdlens.render(buf)
  assert(#vim.api.nvim_buf_get_extmarks(buf, ns, { 0, 0 }, { 0, -1 }, {}) == 1, 'row 0 should render bullet off cursor')
  assert(#vim.api.nvim_buf_get_extmarks(buf, ns, { 1, 0 }, { 1, -1 }, {}) == 0, 'row 1 should be raw on cursor')
end)

test('toggle, disable, enable, and :MdLens command switch rendered and raw modes', function()
  local buf = make_md_buf { '# Title', '', '- Bullet' }
  local ns = vim.api.nvim_get_namespaces()['mdlens']
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  mdlens.render(buf)
  assert(#vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {}) > 0)

  vim.cmd 'MdLens disable'
  assert(mdlens.is_enabled(buf) == false)
  assert(vim.wo.conceallevel == 0)
  assert(#vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {}) == 0)

  vim.cmd 'MdLens enable'
  assert(mdlens.is_enabled(buf) == true)
  assert(vim.wo.conceallevel == 2)
  assert(#vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {}) > 0)

  vim.cmd 'MdLens'
  assert(mdlens.is_enabled(buf) == false)
end)

test('live editing updates rendered extmarks', function()
  local buf = make_md_buf { 'Plain line', 'Another line' }
  local ns = vim.api.nvim_get_namespaces()['mdlens']
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  mdlens.render(buf)
  assert(#vim.api.nvim_buf_get_extmarks(buf, ns, { 0, 0 }, { 0, -1 }, {}) == 0)

  vim.api.nvim_buf_set_lines(buf, 0, 1, false, { '# Now a heading' })
  mdlens.render(buf)
  assert(#vim.api.nvim_buf_get_extmarks(buf, ns, { 0, 0 }, { 0, -1 }, {}) == 2)
end)

test('uneven pipe tables align columns with inline padding and top/bottom box borders', function()
  local buf = make_md_buf {
    '',
    '| Key | Action |',
    '|---|---|',
    '| `gd` | Go to definition |',
    '| `<leader>nh` | Notification history |',
  }
  local ns = vim.api.nvim_get_namespaces()['mdlens']
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  mdlens.render(buf)

  local all = vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
  local top_border, mid_border, bot_border, pad_count = nil, nil, nil, 0
  for _, mark in ipairs(all) do
    local d = mark[4]
    if d.virt_lines and d.virt_lines[1] and d.virt_lines[1][1] then
      local txt = d.virt_lines[1][1][1]
      if txt:find '^┌' then
        top_border = txt
      elseif txt:find '^└' then
        bot_border = txt
      end
    end
    if d.virt_text and d.virt_text[1] then
      local txt = d.virt_text[1][1]
      if txt:find '^├' then
        mid_border = txt
      elseif d.virt_text_pos == 'inline' and d.conceal == '' and #d.virt_text == 2 and txt:match '^ +$' and d.virt_text[2][1] == '│' then
        pad_count = pad_count + 1
      end
    end
  end
  assert(top_border and mid_border and bot_border, 'expected top, middle, and bottom table borders')
  assert(vim.fn.strdisplaywidth(top_border) == vim.fn.strdisplaywidth(mid_border), 'top and mid borders must match width')
  assert(vim.fn.strdisplaywidth(top_border) == vim.fn.strdisplaywidth(bot_border), 'top and bottom borders must match width')
  assert(pad_count >= 3, 'expected inline padding extmarks for shorter cells, got ' .. pad_count)
end)

test('non-markdown buffers are left untouched', function()
  local buf = make_md_buf({ '# Not markdown', '- Just python comment' }, 'python')
  local ns = vim.api.nvim_get_namespaces()['mdlens']
  mdlens.render(buf)
  assert(#vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {}) == 0)
end)

test('custom setup options (custom icons, custom keymap, command=false) work', function()
  mdlens.setup {
    command = false,
    keymap = '<leader>mr',
    bullets = { '*' },
    checkbox = { unchecked = '[ ] ', checked = '[x] ' },
  }
  local buf = make_md_buf { '', '- [x] Done', '- Plain' }
  local ns = vim.api.nvim_get_namespaces()['mdlens']
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  mdlens.render(buf)

  local maps = vim.api.nvim_buf_get_keymap(buf, 'n')
  local has_map = false
  for _, m in ipairs(maps) do
    if m.desc == 'Toggle MdLens Markdown rendering' then
      has_map = true
    end
  end
  assert(has_map, 'custom buffer-local keymap should be registered')

  local marks = vim.api.nvim_buf_get_extmarks(buf, ns, { 1, 0 }, { 1, -1 }, { details = true })
  assert(marks[1][4].virt_text[1][1] == '[x] ', 'custom checkbox icon should be used')
end)

print(string.format('\nResults: %d passed, %d failed', passed, failed))
if failed > 0 then
  vim.cmd 'cquit 1'
end
