-- Run from nvim/: nvim --headless -u NONE -i NONE -l tests/icons.lua
for _, plugin in ipairs({ 'nvim-web-devicons', 'mini.icons' }) do
  vim.opt.rtp:append(vim.fn.stdpath('data') .. '/site/pack/core/opt/' .. plugin)
end

package.preload['core.loader'] = function() return function() end end
for _, module in ipairs({ 'logs', 'checker', 'cmd', 'keymapping' }) do
  package.preload['core.' .. module] = function() return {} end
end
vim.pack.add = function() end
dofile('init.lua')

local devicons = require('nvim-web-devicons')
local mini = require('mini.icons')
for _, file in ipairs({ 'cspell.json', 'cspell.config.js', '.yamllint', '.yamllint.yaml', 'AGENTS.md', '.markdownlint.json', '.markdownlint-cli2.yaml', '.commitlintrc.yaml', '.tmux.conf', '.gitignore', '.pre-commit-config.yaml', 'example.lua' }) do
  local icon, hl = devicons.get_icon(file)
  local mini_icon, mini_hl = mini.get('file', file)
  assert(icon and icon == mini_icon and hl == mini_hl, file)
end
assert(devicons.get_icon('.tmux.conf') == '')
assert(devicons.get_icon('.commitlintrc.yaml') == '󰜘')
assert(devicons.get_icon('.markdownlint.json') == '')
assert(devicons.get_icon('.yamllint') == '')
assert(devicons.get_icon('AGENTS.md') == '󰚩')
assert(devicons.get_icon('cspell.json') == '󰓆')
for _, prefix in ipairs({ '', '.' }) do
  for _, name in ipairs({ 'cspell.json', 'cSpell.json', 'cspell.jsonc', 'cspell.yaml', 'cspell.yml',
    'cspell.config.json', 'cspell.config.jsonc', 'cspell.config.yaml', 'cspell.config.yml',
    'cspell.config.js', 'cspell.config.cjs', 'cspell.config.mjs', 'cspell.config.ts',
    'cspell.config.cts', 'cspell.config.mts', 'cspell.config.toml' }) do
    local file = prefix .. name
    assert(devicons.get_icon(file) == '󰓆' and mini.get('file', file) == '󰓆', file)
  end
end
assert(mini.get('directory', 'nvim'))
print('Icon integration checks passed')
