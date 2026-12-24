-- In-place Markdown renderer using Neovim's built-in Tree-sitter (`markdown` + `markdown_inline`) and extmarks.
-- Renders headings, emphasis, links, lists, checkboxes, blockquotes, rules, code blocks, and tables
-- inside the editable buffer while revealing raw Markdown on the cursor line and in Insert mode.
local M = {}

local ns = vim.api.nvim_create_namespace 'mdlens'

local defaults = {
  enabled = true,
  filetypes = { 'markdown' },
  conceallevel = 2,
  concealcursor = '', -- Empty reveals raw Markdown on the cursor line in Normal and Insert modes.
  command = 'MdLens', -- Set to false to disable the user command.
  keymap = false, -- Optional buffer-local toggle keymap, e.g. '<leader>tm'.
  heading_markers = { '▌ ', '▎ ', '▪ ', '▫ ', '· ', '· ' },
  bullets = { '•', '◦', '▪' },
  checkbox = { unchecked = '☐ ', checked = '☑ ' },
  quote = '▎',
  rule_char = '─',
}

local default_highlights = {
  MdLensH1 = { link = '@markup.heading.1.markdown' },
  MdLensH2 = { link = '@markup.heading.2.markdown' },
  MdLensH3 = { link = '@markup.heading.3.markdown' },
  MdLensH4 = { link = '@markup.heading.4.markdown' },
  MdLensH5 = { link = '@markup.heading.5.markdown' },
  MdLensH6 = { link = '@markup.heading.6.markdown' },
  MdLensCodeBlock = { link = 'CursorLine' },
  MdLensCodeLang = { link = 'StatusLine' },
  MdLensBullet = { link = 'Special' },
  MdLensTodoUnchecked = { link = 'DiagnosticWarn' },
  MdLensTodoChecked = { link = 'DiagnosticOk' },
  MdLensQuote = { link = 'Comment' },
  MdLensRule = { link = 'FloatBorder' },
  MdLensTableHead = { link = 'CursorLine' },
  MdLensTableBorder = { link = 'FloatBorder' },
}

local config = vim.deepcopy(defaults)
local parsed_query = nil

local function set_highlights()
  for group, spec in pairs(default_highlights) do
    -- `default = true` lets colorschemes and user configs override any MdLens* highlight group.
    vim.api.nvim_set_hl(0, group, vim.tbl_extend('keep', { default = true }, spec))
  end
end

---@return vim.treesitter.Query|nil
local function get_query()
  if parsed_query ~= nil then
    return parsed_query or nil
  end
  local ok, q = pcall(
    vim.treesitter.query.parse,
    'markdown',
    [[
    (atx_heading) @heading
    (list_item) @list_item
    (block_quote_marker) @quote
    (thematic_break) @rule
    (fenced_code_block) @code_block
    (pipe_table) @table
  ]]
  )
  parsed_query = ok and q or false
  return parsed_query or nil
end

---@param bufnr? integer
---@return integer
local function resolve_bufnr(bufnr)
  return (not bufnr or bufnr == 0) and vim.api.nvim_get_current_buf() or bufnr
end

---@param bufnr integer
---@return boolean
local function matches_filetype(bufnr)
  return vim.tbl_contains(config.filetypes, vim.bo[bufnr].filetype)
end

---@param bufnr integer
---@param enabled boolean
local function apply_window_conceal(bufnr, enabled)
  for _, win in ipairs(vim.fn.win_findbuf(bufnr)) do
    vim.wo[win].conceallevel = enabled and config.conceallevel or 0
    vim.wo[win].concealcursor = enabled and config.concealcursor or ''
  end
end

---@param bufnr integer
---@param node TSNode
---@param cursor_row integer
local function render_heading(bufnr, node, cursor_row)
  local marker = node:child(0)
  if not marker then
    return
  end
  local level = tonumber(marker:type():match '^atx_h(%d)_marker$')
  if not level then
    return
  end

  local row, sc, _, ec = marker:range()
  local hl = 'MdLensH' .. level
  vim.api.nvim_buf_set_extmark(bufnr, ns, row, 0, { line_hl_group = hl, hl_eol = true })

  -- Keep raw `#` markers visible on the cursor line so headings stay easy to edit.
  if row == cursor_row then
    return
  end
  local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ''
  local end_col = line:sub(ec + 1, ec + 1) == ' ' and (ec + 1) or ec
  local icon = config.heading_markers[level] or config.heading_markers[#config.heading_markers] or ''
  vim.api.nvim_buf_set_extmark(bufnr, ns, row, sc, {
    end_col = end_col,
    conceal = '',
    virt_text = { { icon, hl } },
    virt_text_pos = 'inline',
  })
end

---@param node TSNode
---@return integer
local function list_depth(node)
  local depth, parent = 0, node:parent()
  while parent do
    if parent:type() == 'list' then
      depth = depth + 1
    end
    parent = parent:parent()
  end
  return math.max(depth, 1)
end

---@param bufnr integer
---@param node TSNode
---@param cursor_row integer
local function render_list_item(bufnr, node, cursor_row)
  local marker, task = nil, nil
  for child in node:iter_children() do
    local t = child:type()
    if t == 'list_marker_minus' or t == 'list_marker_plus' or t == 'list_marker_star' then
      marker = child
    elseif t == 'task_list_marker_unchecked' or t == 'task_list_marker_checked' then
      task = child
    end
  end
  if not marker then
    return
  end

  local row, sc = marker:range()
  if row == cursor_row then
    return
  end

  if task then
    local _, _, _, tec = task:range()
    local checked = task:type() == 'task_list_marker_checked'
    local icon = checked and config.checkbox.checked or config.checkbox.unchecked
    local hl = checked and 'MdLensTodoChecked' or 'MdLensTodoUnchecked'
    vim.api.nvim_buf_set_extmark(bufnr, ns, row, sc, {
      end_col = tec,
      conceal = '',
      virt_text = { { icon, hl } },
      virt_text_pos = 'inline',
    })
    return
  end

  local icon = config.bullets[((list_depth(node) - 1) % #config.bullets) + 1]
  vim.api.nvim_buf_set_extmark(bufnr, ns, row, sc, {
    virt_text = { { icon, 'MdLensBullet' } },
    virt_text_pos = 'overlay',
  })
end

---@param bufnr integer
---@param node TSNode
---@param cursor_row integer
local function render_code_block(bufnr, node, cursor_row)
  local sr, _, er = node:range()
  local lang = ''
  local content_start = nil

  for child in node:iter_children() do
    local t = child:type()
    if t == 'info_string' then
      lang = vim.trim(vim.treesitter.get_node_text(child, bufnr))
    elseif t == 'code_fence_content' then
      content_start = child:range()
    end
  end

  local first_body = content_start or (sr + 1)
  local last_body = math.max(first_body - 1, er - 2)
  for row = first_body, last_body do
    vim.api.nvim_buf_set_extmark(bufnr, ns, row, 0, { line_hl_group = 'MdLensCodeBlock', hl_eol = true })
  end

  -- Built-in markdown highlights conceal fence lines; show a language header above the body when off the fence.
  if lang ~= '' and cursor_row ~= sr and first_body <= vim.api.nvim_buf_line_count(bufnr) - 1 then
    vim.api.nvim_buf_set_extmark(bufnr, ns, first_body, 0, {
      virt_lines = { { { ' ' .. lang .. ' ', 'MdLensCodeLang' } } },
      virt_lines_above = true,
    })
  end
end

-- Estimate a table cell's visible display width after Tree-sitter `markdown_inline` conceals.
---@param raw string
---@return integer
local function visible_cell_width(raw)
  local text = raw
  -- Links `[label](url)` conceal `[`, `]`, and `(url)`, leaving `label`.
  text = text:gsub('%[([^%]]+)%]%([^%)]+%)', '%1')
  -- Inline code `` `x` ``, bold `**x**`, strikethrough `~~x~~`, italic `*x*` conceal their markers.
  text = text:gsub('`([^`]+)`', '%1')
  text = text:gsub('%*%*([^%*]+)%*%*', '%1')
  text = text:gsub('~~([^~]+)~~', '%1')
  text = text:gsub('%*([^%*]+)%*', '%1')
  return vim.fn.strdisplaywidth(text)
end

-- Build a horizontal box-drawing border line matching `col_widths`.
---@param col_widths integer[]
---@param left string
---@param mid string
---@param right string
---@return string
local function table_border(col_widths, left, mid, right)
  local parts = {}
  for _, w in ipairs(col_widths) do
    table.insert(parts, string.rep('─', w))
  end
  return left .. table.concat(parts, mid) .. right
end

---@param bufnr integer
---@param node TSNode
---@param cursor_row integer
local function render_table(bufnr, node, cursor_row)
  local rows = {}
  local col_widths = {}
  local first_row, last_row = nil, nil

  -- Pass 1: collect every row's pipe columns and compute max visible width per column.
  for child in node:iter_children() do
    local t = child:type()
    if t == 'pipe_table_header' or t == 'pipe_table_delimiter_row' or t == 'pipe_table_row' then
      local row = child:range()
      first_row = first_row or row
      last_row = row
      local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ''
      local pipes = {}
      for cell in child:iter_children() do
        if cell:type() == '|' then
          local _, pc = cell:range()
          table.insert(pipes, pc)
        end
      end

      local vis_widths = {}
      if t ~= 'pipe_table_delimiter_row' then
        for i = 1, #pipes - 1 do
          local slice = line:sub(pipes[i] + 2, pipes[i + 1])
          local w = visible_cell_width(slice)
          vis_widths[i] = w
          col_widths[i] = math.max(col_widths[i] or 3, w)
        end
      end
      table.insert(rows, { kind = t, row = row, line = line, pipes = pipes, vis_widths = vis_widths })
    end
  end

  if #col_widths == 0 or not first_row or not last_row then
    return
  end

  -- Top and bottom box borders framing the whole table.
  vim.api.nvim_buf_set_extmark(bufnr, ns, first_row, 0, {
    virt_lines = { { { table_border(col_widths, '┌', '┬', '┐'), 'MdLensTableBorder' } } },
    virt_lines_above = true,
  })
  vim.api.nvim_buf_set_extmark(bufnr, ns, last_row, 0, {
    virt_lines = { { { table_border(col_widths, '└', '┴', '┘'), 'MdLensTableBorder' } } },
  })

  -- Pass 2: align columns with inline padding and draw clean box-drawing borders.
  for _, info in ipairs(rows) do
    if info.kind == 'pipe_table_header' then
      -- Highlight only across the table row width instead of extending past the right border.
      vim.api.nvim_buf_set_extmark(bufnr, ns, info.row, 0, { end_col = #info.line, hl_group = 'MdLensTableHead' })
    end

    if info.row ~= cursor_row then
      if info.kind == 'pipe_table_delimiter_row' then
        vim.api.nvim_buf_set_extmark(bufnr, ns, info.row, 0, {
          end_col = #info.line,
          conceal = '',
          virt_text = { { table_border(col_widths, '├', '┼', '┤'), 'MdLensTableBorder' } },
          virt_text_pos = 'inline',
        })
      else
        local pad_hl = info.kind == 'pipe_table_header' and 'MdLensTableHead' or 'Normal'
        for i, pc in ipairs(info.pipes) do
          -- Conceal the raw `|` and emit `<padding>│` inline so there is only one aligned border.
          local pad = (i > 1 and info.vis_widths[i - 1]) and math.max(0, col_widths[i - 1] - info.vis_widths[i - 1]) or 0
          local chunks = {}
          if pad > 0 then
            table.insert(chunks, { string.rep(' ', pad), pad_hl })
          end
          table.insert(chunks, { '│', 'MdLensTableBorder' })
          vim.api.nvim_buf_set_extmark(bufnr, ns, info.row, pc, {
            end_col = pc + 1,
            conceal = '',
            virt_text = chunks,
            virt_text_pos = 'inline',
          })
        end
      end
    end
  end
end

---Return whether rendering is currently enabled for `bufnr`.
---@param bufnr? integer
---@return boolean
function M.is_enabled(bufnr)
  bufnr = resolve_bufnr(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end
  if vim.b[bufnr].mdlens_enabled == nil then
    return config.enabled
  end
  return vim.b[bufnr].mdlens_enabled
end

---Render Markdown decorations in-place for `bufnr`.
---@param bufnr? integer
function M.render(bufnr)
  bufnr = resolve_bufnr(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) or not matches_filetype(bufnr) then
    return
  end

  vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
  if not M.is_enabled(bufnr) then
    return
  end

  local q = get_query()
  if not q then
    return
  end

  local ok, parser = pcall(vim.treesitter.get_parser, bufnr, 'markdown')
  if not ok or not parser then
    -- Guard in case the markdown Tree-sitter parser is unavailable.
    return
  end

  local trees = parser:parse()
  if not trees or not trees[1] then
    return
  end

  local cursor_row = bufnr == vim.api.nvim_get_current_buf() and (vim.api.nvim_win_get_cursor(0)[1] - 1) or -1
  local win_width = math.max(20, vim.api.nvim_win_get_width(0) - 6)

  for id, node in q:iter_captures(trees[1]:root(), bufnr, 0, -1) do
    local name = q.captures[id]
    if name == 'heading' then
      render_heading(bufnr, node, cursor_row)
    elseif name == 'list_item' then
      render_list_item(bufnr, node, cursor_row)
    elseif name == 'quote' then
      local row, sc = node:range()
      if row ~= cursor_row then
        vim.api.nvim_buf_set_extmark(bufnr, ns, row, sc, {
          virt_text = { { config.quote, 'MdLensQuote' } },
          virt_text_pos = 'overlay',
        })
      end
    elseif name == 'rule' then
      local row = node:range()
      if row ~= cursor_row then
        vim.api.nvim_buf_set_extmark(bufnr, ns, row, 0, {
          virt_text = { { string.rep(config.rule_char, win_width), 'MdLensRule' } },
          virt_text_pos = 'overlay',
        })
      end
    elseif name == 'code_block' then
      render_code_block(bufnr, node, cursor_row)
    elseif name == 'table' then
      render_table(bufnr, node, cursor_row)
    end
  end
end

---Enable in-place rendering for `bufnr`.
---@param bufnr? integer
function M.enable(bufnr)
  bufnr = resolve_bufnr(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end
  vim.b[bufnr].mdlens_enabled = true
  apply_window_conceal(bufnr, true)
  M.render(bufnr)
end

---Disable in-place rendering (show raw Markdown) for `bufnr`.
---@param bufnr? integer
function M.disable(bufnr)
  bufnr = resolve_bufnr(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end
  vim.b[bufnr].mdlens_enabled = false
  apply_window_conceal(bufnr, false)
  vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
end

---Toggle between rendered view and raw Markdown source for `bufnr`.
---@param bufnr? integer
function M.toggle(bufnr)
  bufnr = resolve_bufnr(bufnr)
  if M.is_enabled(bufnr) then
    M.disable(bufnr)
  else
    M.enable(bufnr)
  end
end

---@param bufnr integer
local function attach(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) or not matches_filetype(bufnr) then
    return
  end
  if vim.b[bufnr].mdlens_attached then
    M.render(bufnr)
    return
  end
  vim.b[bufnr].mdlens_attached = true

  pcall(vim.treesitter.start, bufnr, 'markdown')
  apply_window_conceal(bufnr, M.is_enabled(bufnr))

  if type(config.keymap) == 'string' and config.keymap ~= '' then
    vim.keymap.set('n', config.keymap, function()
      M.toggle(bufnr)
    end, { buffer = bufnr, desc = 'Toggle MdLens Markdown rendering' })
  end

  local buf_group = vim.api.nvim_create_augroup('mdlens-buf-' .. bufnr, { clear = true })
  vim.api.nvim_create_autocmd({ 'BufWinEnter', 'TextChanged', 'TextChangedI', 'CursorMoved', 'CursorMovedI', 'InsertEnter', 'InsertLeave' }, {
    group = buf_group,
    buffer = bufnr,
    callback = function()
      apply_window_conceal(bufnr, M.is_enabled(bufnr))
      M.render(bufnr)
    end,
  })

  M.render(bufnr)
end

---Configure and activate mdlens.nvim.
---@param opts? table
function M.setup(opts)
  config = vim.tbl_deep_extend('force', vim.deepcopy(defaults), opts or {})
  set_highlights()

  local group = vim.api.nvim_create_augroup('mdlens', { clear = true })
  vim.api.nvim_create_autocmd('ColorScheme', { group = group, callback = set_highlights })
  vim.api.nvim_create_autocmd('FileType', {
    group = group,
    pattern = config.filetypes,
    callback = function(args)
      attach(args.buf)
    end,
  })

  if type(config.command) == 'string' and config.command ~= '' then
    pcall(vim.api.nvim_del_user_command, config.command)
    local subcommands = { toggle = M.toggle, enable = M.enable, disable = M.disable }
    vim.api.nvim_create_user_command(config.command, function(cmd_opts)
      local sub = cmd_opts.args ~= '' and cmd_opts.args:lower() or 'toggle'
      local action = subcommands[sub]
      if not action then
        vim.notify('Usage: :' .. config.command .. ' [toggle|enable|disable]', vim.log.levels.ERROR, { title = 'mdlens' })
        return
      end
      action(0)
    end, {
      nargs = '?',
      complete = function()
        return { 'toggle', 'enable', 'disable' }
      end,
      desc = 'Toggle, enable, or disable in-place Markdown rendering',
    })
  end

  -- Attach to any matching buffers that were already open before setup() ran.
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) and matches_filetype(bufnr) then
      attach(bufnr)
    end
  end
end

return M
