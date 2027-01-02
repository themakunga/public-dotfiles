_G.Loader = require('core.loader')
_G.Log = require('core.logs')
_G.Checker = require('core.checker')
_G.CMD = require('core.cmd')
_G.KM = require('core.keymapping')

if vim.env.DIFFBANDIT_NVIM then
  vim.opt.runtimepath:append(vim.env.DIFFBANDIT_NVIM)
end

Loader('settings.options')
Loader('settings.keymaps')
Loader('commands.init')

local plugins = {
  'snacks_notifier',
  'colorscheme',
  'bufferline',
  'window-borders',
  'alpha',
  'fzf',
  'oil',
  'lsp',
  'completion',
  'nvim-autopairs',
  'nvim-lualine',
  'conform',
  'nvim-tree',
  'dressing',
  'mini',
  'nvim-autopairs',
  'mini_hipatterns',
  'sops',
  'sort',
  'tmux_nvim',
  'toggle-term',
  'trouble',
  'nvim-treesitter',
  'ipynb',
  'render-markdown',
  'obsidian-nvim',
  'clipboard-image',
  'gitblame',
  'lazygit',
  'gitsigns',
  'octo',
  'gitlab',
  'github-actions',
  'gh-versions',
  'which-key',
  'codecompanion',
  'claude-code',
  'codex',
  'local-ai',
  'tennant',
  'tuxedo',
  'todotxt',
  'tiny-cmdline',
  'treesj',
  'modificator-nvim',
  'nvim-hlslens',
  'nvim-chainsaw',
  'tabout-nvim',
}

vim.pack.add({
  { src = 'https://github.com/nvim-lua/plenary.nvim' },
  { src = 'https://github.com/nvim-tree/nvim-web-devicons' },
  { src = 'https://github.com/echasnovski/mini.icons' },
  { src = 'https://github.com/MunifTanjim/nui.nvim' },
  { src = 'https://github.com/folke/snacks.nvim' },
  { src = 'https://github.com/nvim-tree/nvim-web-devicons' },
  { src = 'https://github.com/stevearc/dressing.nvim' },
  { src = 'https://github.com/dlyongemallo/diffview-plus.nvim' },
  { src = 'https://github.com/MunifTanjim/nui.nvim' },
})

require('nvim-web-devicons').setup({
  override_by_filename = {
    ['.commitlintrc.yaml'] = { icon = '󰜘', color = '#2b9689', name = 'CommitlintConfig' },
    ['.tmux.conf'] = { icon = '', color = '#14ba19', name = 'Tmux' },
  },
})

local devicons = require('nvim-web-devicons')
local icons = { file = {}, extension = {} }
for category, entries in pairs({ file = devicons.get_icons_by_filename(), extension = devicons.get_icons_by_extension() }) do
  for name, icon in pairs(entries) do
    icons[category][name:lower()] = { glyph = icon.icon, hl = 'DevIcon' .. icon.name }
  end
end
for _, name in ipairs({
  '.markdownlint.json', '.markdownlint.jsonc', '.markdownlint.yaml', '.markdownlint.yml',
  '.markdownlint-cli2.jsonc', '.markdownlint-cli2.yaml', '.markdownlintignore',
}) do
  icons.file[name] = { glyph = '', hl = 'MiniIconsBlue' }
end
for _, name in ipairs({ '.yamllint', '.yamllint.yaml', '.yamllint.yml' }) do
  icons.file[name] = { glyph = '', hl = 'MiniIconsYellow' }
end
for _, prefix in ipairs({ '', '.' }) do
  for _, extension in ipairs({ 'json', 'jsonc', 'yaml', 'yml' }) do
    icons.file[prefix .. 'cspell.' .. extension] = { glyph = '󰓆', hl = 'MiniIconsGreen' }
  end
  icons.file[prefix .. 'cSpell.json'] = { glyph = '󰓆', hl = 'MiniIconsGreen' }
  for _, extension in ipairs({ 'json', 'jsonc', 'yaml', 'yml', 'js', 'cjs', 'mjs', 'ts', 'cts', 'mts', 'toml' }) do
    icons.file[prefix .. 'cspell.config.' .. extension] = { glyph = '󰓆', hl = 'MiniIconsGreen' }
  end
end
icons.file['AGENTS.md'] = { glyph = '󰚩', hl = 'MiniIconsCyan' }
require('mini.icons').setup(icons)
require('mini.icons').mock_nvim_web_devicons()

for _, plugin in ipairs(plugins) do
  Loader('plugins.' .. plugin)
end
