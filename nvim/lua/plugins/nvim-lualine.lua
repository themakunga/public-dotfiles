local M = {}

M.plugin = function()
  vim.pack.add({
    { src = 'https://github.com/nvim-lualine/lualine.nvim' },
  })

  if not Checker.check('lualine') then
    return
  end

  -- Match the Tokyo Night Moon palette used by tmux.
  local c = {
    bg = '#222436',
    fg = '#c8d3f5',
    gray = '#3a3f5a',
    dark = '#444a73',
    blue = '#82aaff',
    green = '#c3e88d',
    magenta = '#c099ff',
    red = '#ff757f',
    yellow = '#ffc777',
    black = '#1b1d2b',
  }

  local theme = {
    normal = {
      a = { fg = c.black, bg = c.blue, gui = 'bold' },
      b = { fg = c.fg, bg = c.gray },
      c = { fg = c.fg, bg = c.bg },
    },
    insert = { a = { fg = c.black, bg = c.green, gui = 'bold' } },
    visual = { a = { fg = c.black, bg = c.magenta, gui = 'bold' } },
    replace = { a = { fg = c.black, bg = c.red, gui = 'bold' } },
    command = { a = { fg = c.black, bg = c.yellow, gui = 'bold' } },
    inactive = { a = { fg = c.fg, bg = c.dark }, b = { fg = c.fg, bg = c.gray }, c = { fg = c.fg, bg = c.bg } },
  }

  local pill = { left = '', right = '' }
  -- Lualine merges adjacent separators unless the bar background separates them.
  local function gap()
    return { ' ', type = 'stl', padding = 0, color = { bg = c.bg } }
  end

  local function cwd_2()
    local parts = vim.split(vim.fn.getcwd(), '/', { plain = true })
    local n = #parts
    local path = n >= 2 and (parts[n - 1] .. '/' .. parts[n]) or (parts[n] or '')
    return '󰉖 ' .. path
  end

  require('lualine').setup({
    options = {
      theme = theme,
      section_separators = { left = '', right = '' },
      component_separators = { left = '', right = '' },
      globalstatus = true,
    },
    sections = {
      lualine_a = { gap(), { 'mode', separator = pill } },
      lualine_b = {
        gap(),
        { 'branch', color = { fg = c.blue, bg = c.gray }, separator = pill },
        gap(),
        {
          'diff',
          separator = pill,
          diff_color = { added = { fg = c.green }, modified = { fg = c.yellow }, removed = { fg = c.red } },
        },
      },
      lualine_c = { gap(), { 'filename', path = 1, color = { fg = c.fg, bg = c.dark }, separator = pill } },
      lualine_x = {},
      lualine_y = { { 'diagnostics', separator = pill }, gap(), { 'filetype', separator = pill }, gap() },
      lualine_z = { { cwd_2, color = { fg = c.black, bg = c.magenta, gui = 'bold' }, separator = pill }, gap() },
    },
    inactive_sections = {
      lualine_c = { { 'filename', path = 1, color = { fg = c.fg, bg = c.dark }, separator = pill } },
      lualine_x = { { 'location', color = { fg = c.fg, bg = c.gray }, separator = pill } },
    },
  })
end

return M
