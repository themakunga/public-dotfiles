-- Run from nvim/: nvim --headless -u NONE -i NONE -l tests/gh-versions.lua
vim.o.hidden = true
vim.g.mapleader = ' '
local function update(row, expected, version, col)
  vim.api.nvim_win_set_cursor(0, { row, col or 0 })
  if version then
    vim.cmd('UpdateVersion ' .. version)
  else
    vim.api.nvim_feedkeys(' U', 'xt', false)
  end
  assert(vim.api.nvim_get_current_line() == expected, vim.api.nvim_get_current_line())
end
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
local requests = {}
local latest = 'v7.0.1'
vim.system = function(cmd, _, callback)
  table.insert(requests, cmd[1] == 'npm' and cmd[4] or cmd[5])
  if cmd[1] == 'glab' then
    callback({ code = 0, stdout = vim.json.encode({ { name = latest } }) })
    return
  end
  callback({ code = 0, stdout = latest .. '\n' })
end

dofile('lua/plugins/gh-versions.lua').plugin()
vim.cmd.edit(path)
assert(vim.wait(1000, function()
  return #vim.diagnostic.get(0) == 6
end))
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
assert(vim.wait(1000, function()
  return #vim.diagnostic.get(0) == 6
end))
assert(vim.diagnostic.get(0)[1].severity == vim.diagnostic.severity.WARN)
update(3, '  - uses: actions/example@v7.1.0-rc.1')
assert(vim.bo.modified)
requests = {}
latest = 'v7.0.1'
local config = root .. '/.pre-commit-config.yaml'
vim.fn.writefile({
  'repos:',
  '  - repo: "https://github.com/example/first.git"',
  '    rev: v7 # exact tag required',
  '  - repo: local',
  '    rev: ignored',
  '  - repo: https://gitlab.com/example/team/hooks.git',
  '    rev: v6.0.0',
  '  - rev: "v7.0.1"',
  '    repo: https://github.com/example/second',
  '    hooks:',
  '      - id: format',
  '        additional_dependencies: [prettier@3.2.5, unpinned, eslint@9.0.0]',
  '      - id: lint',
  '        additional_dependencies:',
  '          - "@scope/lint@7.0.1"',
}, config)
vim.cmd.edit(config)
assert(
  vim.wait(1000, function()
    return #vim.diagnostic.get(0) == 5
  end),
  vim.inspect(requests)
)
assert(
  vim.deep_equal(requests, {
    'repos/example/first/tags?per_page=1',
    'projects/example%2Fteam%2Fhooks/repository/tags?per_page=1',
    'prettier',
    'eslint',
    '@scope/lint',
    'repos/example/second/tags?per_page=1',
  }),
  vim.inspect(requests)
)
local hooks = {}
for _, d in ipairs(vim.diagnostic.get(0)) do
  hooks[d.lnum] = d.message
end
assert(hooks[2] == '⬆ example/first: v7 → v7.0.1')
assert(hooks[6] == '⬆ example/team/hooks: v6.0.0 → v7.0.1')
assert(hooks[7] == '✓ example/second@v7.0.1 is latest')
assert(hooks[11] == '⬆ prettier: 3.2.5 → v7.0.1  ⬆ eslint: 9.0.0 → v7.0.1')
assert(hooks[14]:find('@scope/lint', 1, true))
assert(vim.fn.maparg('<leader>U', 'n', false, true).buffer == 1)
update(3, '    rev: v7.0.1 # exact tag required')
update(8, '  - rev: "v8.0.0"', 'v8.0.0')
assert(vim.wait(1000, function()
  return #vim.diagnostic.get(0) == 5
end))
local packages = vim.api.nvim_buf_get_lines(0, 11, 12, false)[1]
update(12, '        additional_dependencies: [prettier@3.2.5, unpinned, eslint@v7.0.1]', nil, packages:find('eslint'))
assert(vim.fn.readfile(config)[3] == '    rev: v7 # exact tag required')
local ci = root .. '/.gitlab-ci.yml'
vim.fn.writefile({
  'include:',
  '  - project: example/group/pipeline',
  '    ref: v7.0.1',
  '  - component: gitlab.com/example/group/checker/test@v6',
  '  - local: job.yml',
  '  - project: example/dynamic',
  '    ref: $CI_COMMIT_REF_NAME',
}, ci)
vim.cmd.edit(ci)
assert(
  vim.wait(1000, function()
    return #vim.diagnostic.get(0) == 2
  end),
  vim.inspect(requests)
)
local includes = vim.diagnostic.get(0)
assert(includes[1].lnum == 2 and includes[1].message == '✓ example/group/pipeline@v7.0.1 is latest')
assert(includes[2].lnum == 3 and includes[2].message == '⬆ example/group/checker: v6 → v7.0.1')
update(4, '  - component: gitlab.com/example/group/checker/test@v7.0.1')
update(3, '    ref: v8.1.0', 'v8.1.0')
assert(vim.wait(1000, function()
  return #vim.diagnostic.get(0) == 2
end))
local notify = vim.notify
local warning
vim.notify = function(message)
  warning = message
end
vim.api.nvim_set_current_line('    ref: v9.0.0')
update(3, '    ref: v9.0.0')
assert(warning:find('Dependency changed', 1, true))
update(4, '  - component: gitlab.com/example/group/checker/test@v7.0.1', 'v8#comment')
assert(warning == 'Invalid version')
vim.notify = notify
vim.fn.mkdir(root .. '/.git', 'p')
vim.fn.mkdir(root .. '/.pipelines/jobs', 'p')
local gitlab = dofile('lsp/gitlab_ci.lua')
for _, name in ipairs({ '.pipelines/build.yml', '.pipelines/jobs/test.yaml', 'other.yaml' }) do
  local pipeline = root .. '/' .. name
  vim.fn.writefile(vim.fn.readfile(ci), pipeline)
  vim.cmd.edit(pipeline)
  local detected
  gitlab.root_dir(0, function(dir)
    detected = dir
  end)
  local expected = name ~= 'other.yaml'
  assert(detected == (expected and vim.uv.fs_realpath(root) or nil), name)
  assert(
    vim.wait(1000, function()
      return #vim.diagnostic.get(0) == (expected and 2 or 0)
    end),
    name
  )
end
vim.cmd.enew()
assert(vim.fn.exists(':UpdateVersion') == 0)
assert(vim.fn.maparg('<leader>U', 'n') == '')
vim.system = system
vim.fn.delete(root, 'rf')
print('GitHub Actions, GitLab CI and pre-commit version diagnostics: OK')
