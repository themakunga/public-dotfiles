---@type vim.lsp.Config
return {
  cmd = { 'tofu-ls', 'serve' },

  filetypes = {
    'terraform',
    'terraform-vars',
    'opentofu',
  },

  root_dir = require('core.terraform')('tofu_ls'),
}
