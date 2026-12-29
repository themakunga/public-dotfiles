local M = {}

local function setup()
  vim.filetype.add({
    extension = {
      Modelfile = 'modelfile',
      modelfile = 'modelfile',
      ini = 'dosini',
      cfg = 'dosini',
      tf = 'terraform', -- Neovim detects empty .tf files as TinyFugue.
      tofu = 'opentofu',
      mdc = 'markdown',
    },

    filename = {
      ['todo.txt'] = 'todotxt',
      ['done.txt'] = 'todotxt',

      -- Ollama
      ['Modelfile'] = 'modelfile',
      ['modelfile'] = 'modelfile',
      ['SKILL'] = 'markdown',
      ['AGENT'] = 'markdown',
      ['AGENTS'] = 'markdown',

      -- podman / docker
      ['Containerfile'] = 'dockerfile',
      ['containerfile'] = 'dockerfile',

      -- Nginx
      ['nginx.conf'] = 'nginx',
    },

    pattern = {
      -- Handlebars templates inherit the underlying document language.
      ['.*%.markdown%.hbs'] = 'markdown',
      ['.*%.md%.hbs'] = 'markdown',
      ['.*%.yaml%.hbs'] = 'yaml',
      ['.*%.yml%.hbs'] = 'yaml',
      ['.*%.toml%.hbs'] = 'toml',

      -- ollama
      ['.*[Mm]odelfile%..*'] = 'modelfile',

      -- podman
      ['.*[Cc]ontainerfile%..*'] = 'dockerfile',

      -- nginx
      ['.*/nginx/.*%.conf'] = 'nginx',
      ['.*/nginx/conf%.d/.*%.conf'] = 'nginx',
      ['.*/nginx/sites%-available/.*'] = 'nginx,',
      ['.*/nginx/sites%-enabled/.*'] = 'nginx,',

      -- tmux
      ['.*/tmux/.*%.conf'] = 'tmux',

      -- hyprland
      ['.*/hypr/.*%.conf'] = 'hyprlang',

      -- ini-like configs
      ['.*/btop/.*%.conf'] = 'dosini',
      ['.*/weechat/.*%.conf'] = 'dosini',
      ['.*/nchat/.*%.conf'] = 'dosini',

      -- neofetch is bash
      ['.*/neofetch/.*%.conf'] = 'bash',

      -- todo.txt format: any file with 'todo' or 'done' in the name
      ['.*todo.*%.txt'] = 'todotxt',
      ['.*done.*%.txt'] = 'todotxt',
    },
  })

  local reg = vim.treesitter.language.register

  reg('ini', 'dosini')
  reg('bash', 'sh')
  reg('terraform', {
    'terraform-vars',
    'opentofu',
    'opentofu-vars',
  })
  reg('yaml', {
    'yaml.github',
    'yaml.gitlab',
    'yaml.helm-values',
    'taml.docker-compose',
  })
end

M.setup = setup

return M
