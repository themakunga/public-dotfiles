-- Run from nvim/: nvim --headless -u NONE -i NONE -l tests/opentofu.lua
vim.opt.runtimepath:prepend(vim.fn.getcwd())
require('plugins.nvim-treesitter.filetypes').setup()
local root = vim.fn.tempname()
vim.fn.mkdir(root .. '/.git', 'p')
root = assert(vim.uv.fs_realpath(root))
vim.cmd('filetype on')
vim.fn.writefile({}, root .. '/main.tf')
for _, name in ipairs({ 'new.tf', 'main.tf' }) do
  vim.cmd.edit(root .. '/' .. name)
  assert(vim.bo.filetype == 'terraform', name .. ' detected as ' .. vim.bo.filetype)
end
local buf = vim.api.nvim_get_current_buf()

local function check(expected)
  local servers = {}
  for _, name in ipairs({ 'terraformls', 'tofu_ls' }) do
    dofile('lsp/' .. name .. '.lua').root_dir(buf, function(dir)
      assert(dir == root)
      table.insert(servers, name)
    end)
  end
  assert(vim.deep_equal(servers, { expected }), vim.inspect(servers))
end

vim.fn.writefile({}, root .. '/other.tofu')
check('tofu_ls')
vim.fn.delete(root .. '/other.tofu')
check('tofu_ls')
vim.fn.writefile({}, root .. '/.terraform-version')
check('terraformls')
vim.fn.writefile({}, root .. '/versions.tofu')
check('tofu_ls')
vim.bo.filetype = 'terraform-stack'
check('terraformls')
vim.bo.filetype = 'opentofu'
check('tofu_ls')
vim.fn.delete(root, 'rf')
assert(vim.filetype.match({ filename = 'example.tofu' }) == 'opentofu')
assert(vim.treesitter.language.get_lang('opentofu') == 'terraform')
