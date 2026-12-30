-- Run from nvim/ with the CSpell pre-commit hook cached:
-- nvim --headless -u NONE -i NONE -l tests/cspell-keys.lua
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.cmd.packadd('trouble.nvim')
vim.g.mapleader = ' '
vim.pack.add = function() end
_G.Checker = require('core.checker')
_G.KM = require('core.keymapping')
require('plugins.trouble').plugin()
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
root = assert(vim.uv.fs_realpath(root))
vim.env.XDG_DATA_HOME = root
assert(vim.fn.stdpath('data') == root .. '/nvim')
local function open(project)
  local dir = root .. '/' .. project
  vim.fn.mkdir(dir, 'p')
  if project == 'other' then
    vim.fn.writefile({ '# Keep this comment', 'language: en', 'words:', '  - example' }, dir .. '/.cspell.yaml')
  else
    vim.fn.writefile({ '{"language":"en"}' }, dir .. '/cspell.json')
  end
  vim.fn.writefile({ 'helllo', 'wrod', 'recieve', 'speling', 'mispelled' }, dir .. '/note.md')
  vim.cmd.edit(dir .. '/note.md')
  vim.bo.filetype = 'markdown'
  local config = dofile('after/lsp/cspell_ls.lua')
  config.name, config.root_dir = 'cspell_ls', dir
  assert(vim.lsp.start(config))
  return vim.api.nvim_get_current_buf()
end
local other = open('other')
local source = open('source')
local function count(buf, n)
  assert(
    vim.wait(6000, function()
      return #vim.diagnostic.get(buf) == n
    end),
    vim.inspect(vim.diagnostic.get(buf))
  )
end
count(source, 5)
count(other, 5)
local function press(key)
  vim.api.nvim_feedkeys(' ' .. key, 'xt', false)
end
for _, key in ipairs({ 'csa', 'caA', 'csf', 'csF', 'cso', 'csO' }) do
  assert(vim.fn.maparg(' ' .. key, 'n') ~= '', key)
end
vim.api.nvim_win_set_cursor(0, { 2, 1 })
press('csF')
count(source, 4)
assert(vim.api.nvim_get_current_line() == 'word')
vim.api.nvim_win_set_cursor(0, { 3, 1 })
press('cso')
count(source, 3)
count(other, 5)
vim.api.nvim_buf_call(other, function()
  vim.api.nvim_win_set_cursor(0, { 2, 1 })
  press('caA')
end)
count(other, 4)
local yaml = root .. '/other/.cspell.yaml'
local config_buf = vim.fn.bufadd(yaml)
vim.fn.bufload(config_buf)
vim.api.nvim_buf_set_lines(config_buf, -1, -1, false, { '# Pending edit' })
local function add_in_other()
  vim.api.nvim_buf_call(other, function()
    vim.api.nvim_win_set_cursor(0, { 3, 1 })
    press('csa')
  end)
end
add_in_other()
assert(vim.bo[config_buf].modified and #vim.fn.readfile(yaml) == 4)
vim.api.nvim_buf_call(config_buf, function()
  vim.cmd('silent write')
end)
add_in_other()
count(other, 3)
local saved = vim.fn.readfile(yaml)
assert(vim.list_contains(saved, '  - recieve') and vim.list_contains(saved, '  - example'))
assert(vim.list_contains(saved, '# Keep this comment') and vim.list_contains(saved, '# Pending edit'))
local view =
  require('trouble').open({ mode = 'diagnostics', focus = true, auto_preview = false, filter = { buf = source } })
local function select_first(n, word)
  assert(vim.wait(4000, function()
    return view:is_open() and view:count() == n
  end))
  view.win:focus()
  assert(
    vim.wait(3000, function()
      view:move({ idx = 1 })
      local item = view:at().item
      return item and item.item.message:find(word, 1, true)
    end),
    word
  )
end
select_first(3, 'helllo')
local panel = vim.api.nvim_get_current_buf()
for _, key in ipairs({ 'csa', 'caA', 'csf', 'csF', 'cso', 'csO' }) do
  assert(vim.fn.maparg(' ' .. key, 'n') ~= '', key)
end
vim.ui.select = function(actions, opts, choose)
  assert(vim.api.nvim_get_current_buf() == panel)
  assert(#actions > 1 and opts.format_item(actions[1]) == 'hello')
  choose(actions[2])
end
press('csf')
count(source, 2)
assert(vim.api.nvim_buf_get_lines(source, 0, 1, false)[1] == 'HELLO')
assert(vim.api.nvim_get_current_buf() == panel)
select_first(2, 'speling')
press('csa')
count(source, 1)
count(other, 3)
local project = vim.json.decode(table.concat(vim.fn.readfile(root .. '/source/cspell.json'), '\n'))
assert(vim.deep_equal(project.words, { 'speling' }) and project.language == 'en')
assert(vim.deep_equal(saved, vim.fn.readfile(yaml)))
select_first(1, 'mispelled')
press('csO')
count(source, 0)
count(other, 2)
assert(vim.deep_equal(vim.fn.readfile(root .. '/nvim/cspell/words.txt'), { 'wrod' }))
assert(vim.fn.readfile(root .. '/nvim/cspell/ignore.txt')[1] == 'mispelled')
assert(vim.api.nvim_get_current_buf() == panel)
for _, client in ipairs(vim.lsp.get_clients()) do
  client:stop(true)
end
vim.fn.delete(root, 'rf')
print('CSpell editor and Trouble mappings, corrections and dictionary scope: OK')
