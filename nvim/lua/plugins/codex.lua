local M = {}

local codex_buf = nil
local codex_win = nil
local pending_prompt = nil
local paste_mode = '\27[?2004h'
local paste_mode_tail = ''

local function is_codex_installed()
  return vim.fn.executable('codex') == 1
end

local function get_window_config()
  local width  = math.floor(vim.o.columns * 0.95)
  local height = math.floor(vim.o.lines   * 0.3)
  local row    = math.floor(vim.o.lines   * 0.9)
  local col    = math.floor(vim.o.columns * 0.025)
  return {
    relative = 'editor',
    width = width,
    height = height,
    row = row,
    col = col,
    style = 'minimal',
    border = 'rounded',
    title = ' Codex ',
    title_pos = 'center',
  }
end

local function open_window()
  codex_win = vim.api.nvim_open_win(codex_buf, true, get_window_config())
  vim.api.nvim_set_option_value('winhl', 'Normal:NormalFloat,FloatBorder:FloatBorder', { win = codex_win })
end

local function paste_prompt(job)
  if pending_prompt then
    vim.api.nvim_chan_send(job, '\27[200~' .. pending_prompt .. '\27[201~')
    pending_prompt = nil
  end
end

local function show()
  if codex_win and vim.api.nvim_win_is_valid(codex_win) then
    vim.api.nvim_set_current_win(codex_win)
    vim.cmd('startinsert')
    return
  elseif codex_buf and vim.api.nvim_buf_is_valid(codex_buf) then
    open_window()
    vim.cmd('startinsert')
    return
  end

  codex_buf = vim.api.nvim_create_buf(false, true)
  open_window()

  -- Keymaps buffer-local
  local buf_opts = { buffer = codex_buf, silent = true }
  vim.keymap.set('t', '<Esc>',  '<C-\\><C-n>',                    vim.tbl_extend('force', buf_opts, { desc = 'Normal mode' }))
  vim.keymap.set('n', 'x',     '<cmd>Codex<cr>',                  vim.tbl_extend('force', buf_opts, { desc = 'Ocultar Codex' }))
  vim.keymap.set('n', 'q',     '<cmd>Codex<cr>',                  vim.tbl_extend('force', buf_opts, { desc = 'Ocultar Codex' }))
  vim.keymap.set('t', '<C-g>', '<C-\\><C-n><cmd>Codex<cr>',       vim.tbl_extend('force', buf_opts, { desc = 'Ocultar Codex (terminal mode)' }))

  vim.fn.jobstart({ 'codex' }, {
    term = true,
    on_stdout = function(job, data)
      if paste_mode_tail == nil then
        return
      end
      -- Wait for Codex to enable bracketed paste before feeding the editor.
      local output = paste_mode_tail .. table.concat(data, '\n')
      if output:find(paste_mode, 1, true) then
        paste_mode_tail = nil
        paste_prompt(job)
      else
        paste_mode_tail = output:sub(2 - #paste_mode)
      end
    end,
    on_exit = function()
      if codex_win and vim.api.nvim_win_is_valid(codex_win) then
        vim.api.nvim_win_close(codex_win, true)
      end
      codex_buf = nil
      codex_win = nil
      pending_prompt = nil
      paste_mode_tail = ''
    end,
  })

  vim.cmd('startinsert')
end

local function toggle()
  if codex_win and vim.api.nvim_win_is_valid(codex_win) then
    -- Hiding preserves the terminal session.
    vim.api.nvim_win_hide(codex_win)
    codex_win = nil
  else
    show()
  end
end

local function edit_current_file()
  local path = vim.api.nvim_buf_get_name(0)
  if vim.bo.buftype ~= '' or path == '' then
    vim.notify('Codex needs a file buffer', vim.log.levels.WARN)
    return
  end

  pending_prompt = ('Edit %q: '):format(path)
  show()
  if paste_mode_tail == nil then
    paste_prompt(vim.b[codex_buf].terminal_job_id)
  end
end

M.plugin = function()
  if not is_codex_installed() then
    Log.error('Codex not installed')
    return
  end

  CMD.usrcmd('Codex', toggle, { desc = 'Toggle Codex terminal' })

  KM.map({
    motion = '<leader>AXt',
    cmd = toggle,
    opts = { desc = 'Toggle Codex' },
  })
  KM.map({
    motion = '<leader>AXd',
    cmd = edit_current_file,
    opts = { desc = 'Edit current file with Codex' },
  })
end

return M
