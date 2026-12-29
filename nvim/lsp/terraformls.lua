---@type vim.lsp.Config
return {
  cmd = { 'terraform-ls', 'serve' },

  filetypes = {
    'terraform',
    'terraform-vars',
    'terraform-stack',
    'terraform-deploy',
    'terraform-search',
    'terraform-policy',
    'terraform-policytest',
  },

  root_dir = require('core.terraform')('terraformls'),
}
