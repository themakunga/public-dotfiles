-- Run from nvim/: nvim --headless -u NONE -i NONE -l tests/package-versions.lua
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.o.hidden = true
vim.g.mapleader = ' '
local dir = vim.fn.tempname()
vim.fn.mkdir(dir, 'p')
local system = vim.system
vim.system = function(cmd, _, callback)
  local data = '2.3.4'
  if cmd[1] == 'gh' or cmd[1] == 'glab' then
    data = '[{"name":"v1.8.2"},{"name":"2.0.0-beta"}]'
  elseif cmd[1] == 'go' then
    data = 'v1.8.2'
  elseif cmd[1] == 'curl' then
    local url = cmd[#cmd]
    if url:find('ghcr.io/token', 1, true) then
      data = '{"token":"test"}'
    elseif url == 'https://ghcr.io/v2/terraform-linters/tflint/tags/list' then
      data = '{"tags":["latest","v0.62.0","v0.63.0-rc1","1.0.0","v0.61.0"]}'
    elseif url:find('hub.docker', 1, true) then
      data = '{"results":[{"name":"26-alpine"},{"name":"28-slim"},{"name":"27.1-alpine"},{"name":"latest"}]}'
    elseif url:find('packagist') then
      data = '{"packages":{"monolog/monolog":[{"version":"3.14.0"},{"version":"4.0.0-RC1"}]}}'
    elseif url:find('nodejs') then
      data = '[{"version":"v26.0.0"},{"version":"v24.3.0"}]'
    elseif url:find('go.dev', 1, true) then
      data = '[{"version":"go1.27.4","stable":true}]'
    elseif url:find('pypi') then
      data = '{"info":{"version":"6.2.1"}}'
    else
      data = '[{"version":"3.15.1","stable":true},{"version":"3.16.0","stable":false}]'
    end
  end
  callback({ code = 0, stdout = data })
end
dofile('lua/plugins/gh-versions.lua').plugin()
local function open(name, lines, count)
  vim.fn.writefile(lines, dir .. '/' .. name)
  vim.cmd.edit(dir .. '/' .. name)
  assert(
    vim.wait(1000, function()
      return #vim.diagnostic.get(0) == count
    end),
    name .. vim.inspect(vim.diagnostic.get(0))
  )
end
local function update(row, expected, col)
  vim.api.nvim_win_set_cursor(0, { row, col or 0 })
  vim.api.nvim_feedkeys(' U', 'xt', false)
  assert(vim.api.nvim_get_current_line() == expected, vim.api.nvim_get_current_line())
  vim.wait(10)
end
vim.fn.mkdir(dir .. '/.pipelines')
open('.pipelines/verify.yml', {
  'tflint:',
  '  image:',
  '    name: "ghcr.io/terraform-linters/tflint:v0.61.0" # keep',
  '    entrypoint: [\'\']',
  'test:',
  '  image: node:22-alpine',
  'bad:',
  '  image: {name: node:latest}',
  'implicit:',
  '  image: alpine',
  'dynamic:',
  '  image: $CI_IMAGE',
  'pinned:',
  '  image: example.org/app@sha256:abc',
}, 4)
assert(#vim.diagnostic.get(0, { severity = vim.diagnostic.severity.ERROR }) == 2)
update(3, '    name: "ghcr.io/terraform-linters/tflint:v0.62.0" # keep')
vim.cmd('UpdateVersion latest')
assert(vim.api.nvim_get_current_line():find('v0.62.0', 1, true))
update(6, '  image: node:26-alpine')
local saved, err = pcall(vim.cmd.write)
assert(not saved and err:find('Line 8: Image tag latest', 1, true), tostring(err))
assert(vim.fn.readfile(dir .. '/.pipelines/verify.yml')[6] == '  image: node:22-alpine')
vim.api.nvim_buf_set_lines(0, 7, 8, false, { '  image: node:26' })
saved, err = pcall(vim.cmd.write)
assert(not saved and err:find('Line 10: Image tag latest', 1, true), tostring(err))
vim.api.nvim_buf_set_lines(0, 9, 10, false, { '  image: alpine:3' })
vim.cmd('silent write')
assert(not vim.bo.modified)
open('go.mod', {
  'module example.com/demo',
  'go 1.25',
  'toolchain go1.26.2',
  'require (',
  '  golang.org/x/text v1.0.0 // indirect',
  ')',
}, 3)
update(2, 'go 1.27')
update(3, 'toolchain go1.27.4')
update(5, '  golang.org/x/text v1.8.2 // indirect')
open('package.json', {
  '{',
  '"version":"1.0.0",',
  '"engines":{"node":">=22 <25"},',
  '"dependencies":{"@scope/test":"^1.0.0","local":"workspace:*"},',
  '"packageManager":"pnpm@1.2.0"',
  '}',
}, 3)
update(3, '"engines":{"node":">=24 <25"},')
update(4, '"dependencies":{"@scope/test":"^2.3.4","local":"workspace:*"},')
update(5, '"packageManager":"pnpm@2.3.4"')
open('.nvmrc', { '22' }, 1)
update(1, '26')
open('requirements-dev.txt', { 'demo[foo]==1.0.0 ; python_version > "3.9" # keep', 'unpinned' }, 1)
update(1, 'demo[foo]==6.2.1 ; python_version > "3.9" # keep')
open('pyproject.toml', {
  '[project]',
  'version="0.1.0"',
  'requires-python = ">=3.11"',
  'dependencies = ["PyYAML>=6", "jsonschema>=4.18"]',
  '[dependency-groups]',
  'test = ["pytest==1.0.0"]',
}, 3)
update(3, 'requires-python = ">=3.15"')
update(4, 'dependencies = ["PyYAML>=6.2.1", "jsonschema>=4.18"]', 25)
update(6, 'test = ["pytest==6.2.1"]')
open('.python-version', { '3.11.1' }, 1)
update(1, '3.15.1')
open('.go-version', { '1.24.3' }, 1)
update(1, '1.27.4')
open('go.work', { 'go 1.24', 'use ./demo' }, 1)
update(1, 'go 1.27')
vim.cmd('UpdateVersion v1.26')
assert(vim.api.nvim_get_current_line() == 'go 1.26')
open('Package.swift', {
  '  .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.0.0"),',
  '  .package(',
  '    url: "https://gitlab.com/team/repo.git",',
  '    exact: "1.0.0"),',
  '  .package(path: "../Local"),',
  '  // .package(url: "https://github.com/example/test", from: "1.0.0"),',
}, 2)
update(1, '  .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.8.2"),')
update(4, '    exact: "1.8.2"),')
open(
  'Dockerfile.ci',
  { 'FROM --platform=$BUILDPLATFORM node:22-alpine AS build', 'FROM build', 'FROM node:20-alpine@sha256:abc' },
  1
)
update(1, 'FROM --platform=$BUILDPLATFORM node:26-alpine AS build')
open('compose.prod.yaml', {
  'services:',
  '  app:',
  '    image: "node:22-alpine" # keep',
  '  other:',
  '    image: example.org/private/app:1.2.3',
}, 1)
update(3, '    image: "node:26-alpine" # keep')
open('composer.json', { '{', '"require":{"monolog/monolog":"^2.0.0"}', '}' }, 1)
update(2, '"require":{"monolog/monolog":"^3.14.0"}')
for _, kind in ipairs({ 'Workflow', 'WorkflowTemplate', 'ClusterWorkflowTemplate', 'CronWorkflow' }) do
  open(kind .. '.yaml', {
    'apiVersion: argoproj.io/v1alpha1',
    'kind: ' .. kind,
    'spec:',
    '  templates:',
    '    - name: run',
    '      script:',
    '        image: "node:22-alpine" # keep',
    '        source: |',
    '          image: node:22-alpine',
    '      sidecars:',
    '        - image: node:22-alpine',
    '        - image: "{{inputs.parameters.image}}"',
    '    - container: {image: node:22-alpine}',
    '---',
    'apiVersion: v1',
    'kind: Pod',
    'spec:',
    '  containers:',
    '    - image: node:22-alpine',
  }, 3)
  update(13, '    - container: {image: node:26-alpine}')
  update(7, '        image: "node:26-alpine" # keep')
  update(11, '        - image: node:26-alpine')
end
vim.system = system
vim.fn.delete(dir, 'rf')
print('Package versions: OK')
