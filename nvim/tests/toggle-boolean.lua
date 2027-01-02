vim.opt.runtimepath:prepend('nvim')
_G.KM = require('core.keymapping')
require('settings.keymaps').load()

local pairs = {
  { 'true', 'false' }, { 'True', 'False' }, { 'TRUE', 'FALSE' },
  { 'yes', 'no' }, { 'Yes', 'No' }, { 'YES', 'NO' }, { '0', '1' },
}
local keys = vim.api.nvim_replace_termcodes('<leader>tb', true, false, true)
for _, pair in ipairs(pairs) do
  for _, values in ipairs({ pair, { pair[2], pair[1] } }) do
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'value = ' .. values[1] })
    vim.api.nvim_win_set_cursor(0, { 1, 8 })
    vim.api.nvim_feedkeys(keys, 'xt', false)
    assert(vim.api.nvim_get_current_line() == 'value = ' .. values[2])
  end
end

local warning
vim.notify = function(message) warning = message end
vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'untouched' })
vim.api.nvim_win_set_cursor(0, { 1, 0 })
vim.api.nvim_feedkeys(keys, 'xt', false)
assert(vim.api.nvim_get_current_line() == 'untouched' and warning)
