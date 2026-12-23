local M = {}

M.plugin = function()
  vim.pack.add({
    { src = 'https://github.com/ajbucci/ipynb.nvim' },
  })

  if not Checker.check('ipynb') then
    return
  end

  require('ipynb').setup({})
end

return M
