_G.Loader = require('core.loader')
_G.Log = require('core.logs')
_G.Checker = require('core.checker')
_G.CMD = require('core.cmd')
_G.KM = require('core.keymapping')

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

for _, plugin in ipairs(plugins) do
  Loader('plugins.' .. plugin)
end
