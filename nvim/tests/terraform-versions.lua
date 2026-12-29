-- Run from nvim/: nvim --headless -u NONE -i NONE -l tests/terraform-versions.lua
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.o.hidden = true
vim.g.mapleader = ' '
vim.cmd('filetype on')
require('plugins.nvim-treesitter.filetypes').setup()
local root = vim.fn.tempname()
vim.fn.mkdir(root .. '/.git', 'p')
local requests = {}
local system = vim.system
vim.system = function(cmd, _, done)
  table.insert(requests, cmd[5])
  local list = { versions = { { version = '6.9.0' }, { version = '7.0.0-beta1' }, { version = '6.12.3' } } }
  local res = cmd[5]:find('/modules/') and { modules = { list } } or list
  done({ code = 0, stdout = cmd[1] == 'gh' and 'v1.13.2' or vim.json.encode(res) })
end
dofile('lua/plugins/gh-versions.lua').plugin()
local function open(name, lines, count)
  requests = {}
  vim.fn.writefile(lines, root .. '/' .. name)
  vim.cmd.edit(root .. '/' .. name)
  assert(
    vim.wait(1000, function()
      return #vim.diagnostic.get(0) == count
    end),
    vim.inspect(requests)
  )
end
local function update(row, expected, explicit)
  vim.api.nvim_win_set_cursor(0, { row, 0 })
  if explicit then
    vim.cmd('UpdateVersion ' .. explicit)
  else
    vim.api.nvim_feedkeys(' U', 'xt', false)
  end
  assert(vim.api.nvim_get_current_line() == expected, vim.api.nvim_get_current_line())
  vim.wait(10)
end
open('.terraform-version', { '1.10.0' }, 1)
update(1, '1.13.2')
local config = {
  'terraform {',
  '  required_version = ">= 1.11.0, < 2.0.0" # keep',
  '  required_providers {',
  '    aws = {',
  '      version = "~> 6.0"',
  '      source = "hashicorp/aws"',
  '    }',
  '  }',
  '}',
  'module "network" {',
  '  source = "terraform-aws-modules/vpc/aws//modules/vpc"',
  '  version = "6.9.0"',
  '}',
  'module "local" {',
  '  source = "./relative"',
  '  version = "1.0.0"',
  '}',
  'resource "test" "example" { version = "1.0.0" }',
}
open('main.tf', config, 3)
assert(requests[1] == 'repos/hashicorp/terraform/releases/latest', vim.inspect(requests))
assert(requests[2] == 'https://registry.terraform.io/v1/providers/hashicorp/aws/versions')
assert(requests[3] == 'https://registry.terraform.io/v1/modules/terraform-aws-modules/vpc/aws/versions')
update(2, '  required_version = ">= 1.13.2, < 2.0.0" # keep')
update(5, '      version = "~> 6.12"')
update(12, '  version = "6.12.3"')
update(12, '  version = "6.11.0"', 'v6.11.0')
assert(vim.fn.readfile(root .. '/main.tf')[12] == config[12])
open('main.tofu', config, 3)
assert(requests[1] == 'repos/opentofu/opentofu/releases/latest', vim.inspect(requests))
assert(requests[2]:find('registry.opentofu.org', 1, true))
open('providers.tofu', {
  'terraform {',
  '  required_providers {',
  '    aws = { source = "hashicorp/aws", version = "= 6.9.0" }',
  '    random = { source = "registry.terraform.io/hashicorp/random", version = "6.9.0" }',
  '    skipped = { source = "private.example.com/team/custom", version = "1.0.0" }',
  '  }',
  '}',
}, 2)
assert(requests[2] == 'https://registry.terraform.io/v1/providers/hashicorp/random/versions')
update(3, '    aws = { source = "hashicorp/aws", version = "= 6.12.3" }')
open('git.tf', {
  'module "git" {',
  '  source = "git::https://github.com/example/repo.git//modules/vpc?ref=v1.0.0&depth=1"',
  '}',
  'module "branch" { source = "git::https://github.com/example/repo.git?ref=main" }',
}, 1)
assert(requests[1] == 'repos/example/repo/tags?per_page=1')
update(2, '  source = "git::https://github.com/example/repo.git//modules/vpc?ref=v1.13.2&depth=1"')
local versions = require('core.terraform_versions')
local bound = { kind = 'providers', limit = '<', upper = '6.12.3' }
assert(versions.latest('{"versions":[{"version":"6.12.3"},{"version":"6.9.0"}]}', bound) == '6.9.0')
assert(not versions.allowed('6.12.3', bound))
assert(not versions.latest('{"versions":null}', bound))
vim.system = system
vim.fn.delete(root, 'rf')
print('Terraform and OpenTofu version updates: OK')
