-- Run from nvim/: nvim --headless -u NONE -i NONE -l tests/nvim-tree-apps.lua
vim.opt.rtp:prepend(vim.fn.getcwd())

local captured
package.loaded['nvim-tree'] = {
  setup = function(opts)
    captured = opts
  end,
}
vim.pack.add = function() end
_G.KM = { map = function() end }
require('plugins.nvim-tree').plugin()

local function visible_exception(path)
  for _, pattern in ipairs(captured.filters.exclude) do
    if path:match(pattern) then
      return true
    end
  end
  return false
end

assert(visible_exception('/work/workspace/apps'), 'Show the ignored apps root')
for _, app in ipairs({ 'backend', 'backoffice', 'ios', 'android' }) do
  assert(visible_exception('/work/workspace/apps/' .. app), 'Show each nested repository')
end
for _, path in ipairs({
  '/work/workspace/apps-other',
  '/work/workspace/apps/backend/.git',
  '/work/workspace/apps/backoffice/node_modules',
  '/work/workspace/apps/ios/build',
  '/work/workspace/apps/android/.gradle',
}) do
  assert(not visible_exception(path), 'Preserve filtering for ' .. path)
end
print('NvimTree app repository visibility checks passed')
