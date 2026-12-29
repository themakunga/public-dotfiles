-- Run from nvim/ with the Spanish pre-commit dictionary cached:
-- nvim --headless -u NONE -i NONE -l tests/cspell-spanish.lua
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
root = assert(vim.uv.fs_realpath(root))
vim.fn.writefile({
  'version: "0.2"',
  'language: en,es',
  'import: ["@cspell/dict-es-es/cspell-ext.json"]',
}, root .. '/.cspell.yaml')
local config = dofile('after/lsp/cspell_ls.lua')
config.name, config.root_dir = 'cspell_ls', root
vim.cmd.edit(root .. '/note.md')
vim.bo.filetype = 'markdown'
vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'desarrollo infraestructura wrod' })
local id = assert(vim.lsp.start(config))
vim.wait(8000, function()
  return #vim.diagnostic.get(0) > 0
end)
local diagnostics = vim.diagnostic.get(0)
vim.lsp.get_client_by_id(id):stop(true)
vim.cmd('bwipeout!')
vim.fn.delete(root, 'rf')
assert(#diagnostics == 1 and diagnostics[1].message:find('wrod'), vim.inspect(diagnostics))
print('CSpell Spanish dictionary and typo detection: OK')
