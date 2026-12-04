-- Run from nvim/: nvim --headless -u NONE -i NONE -l tests/gh-versions.lua
local root = vim.fn.tempname()
vim.fn.mkdir(root .. '/.github/workflows', 'p')
local path = root .. '/.github/workflows/test.yml'
vim.fn.writefile({
  'steps:',
  '  - uses: actions/example@v7',
  '  - uses: actions/example@v6',
  '  - uses: actions/example@v7.0.1',
  '  - uses: actions/example@v7.0',
  '  - uses: actions/example@v8',
  '  - uses: actions/example@abc123',
}, path)

local system = vim.system
local fn_system = vim.fn.system
local latest = 'v7.0.1'
vim.fn.system = function() return 'test-token' end
vim.system = function(_, _, callback)
  callback({ code = 0, stdout = vim.json.encode({ tag_name = latest }) })
end

dofile('lua/plugins/gh-versions.lua').plugin()
vim.cmd.edit(path)
assert(vim.wait(1000, function() return #vim.diagnostic.get(0) == 6 end))
local diagnostics = vim.diagnostic.get(0)
assert(diagnostics[1].severity == vim.diagnostic.severity.INFO, vim.inspect(diagnostics[1]))
assert(diagnostics[1].message:find('latest major', 1, true))
assert(diagnostics[2].severity == vim.diagnostic.severity.WARN, vim.inspect(diagnostics[2]))
assert(diagnostics[3].severity == vim.diagnostic.severity.INFO, vim.inspect(diagnostics[3]))
assert(diagnostics[4].severity == vim.diagnostic.severity.WARN, vim.inspect(diagnostics[4]))
assert(diagnostics[5].severity == vim.diagnostic.severity.WARN, vim.inspect(diagnostics[5]))
assert(diagnostics[6].severity == vim.diagnostic.severity.WARN, vim.inspect(diagnostics[6]))
latest = 'v7.1.0-rc.1'
vim.api.nvim_exec_autocmds('BufWritePost', { buffer = 0 })
assert(vim.wait(1000, function() return #vim.diagnostic.get(0) == 6 end))
assert(vim.diagnostic.get(0)[1].severity == vim.diagnostic.severity.WARN)
vim.system, vim.fn.system = system, fn_system
vim.fn.delete(root, 'rf')
print('GitHub Actions major version diagnostics: OK')
