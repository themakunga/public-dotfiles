-- Run: nvim --headless -u NONE -i NONE -l ~/.public-dotfiles/nvim/tests/codex.lua
vim.opt.runtimepath:prepend(vim.fn.expand('~/.config/nvim'))
vim.g.mapleader = ' '
_G.Log = { error = function(msg) error(msg) end }
_G.KM = require('core.keymapping')
_G.CMD = require('core.cmd')
-- Exercise the terminal lifecycle without submitting a prompt to Codex.
local jobstart = vim.fn.jobstart
local sent = {}
local chan_send = vim.api.nvim_chan_send
vim.api.nvim_chan_send = function(job, text)
  sent[#sent + 1] = { job, text }
  return chan_send(job, text)
end
vim.fn.jobstart = function(cmd, opts)
  assert(vim.deep_equal(cmd, { 'codex' }) and opts.term)
  return jobstart({ 'sh', '-c', [[printf '\033[?20'; sleep 0.05; printf '04h'; exec cat]] }, opts)
end
require('core.loader')('plugins.codex')
assert(vim.fn.exists(':Codex') == 2)
assert(type(vim.fn.maparg('<leader>AXt', 'n', false, true).callback) == 'function')
local edit = vim.fn.maparg('<leader>AXd', 'n', false, true).callback
assert(type(edit) == 'function')
vim.cmd.Codex()
local buf = vim.api.nvim_get_current_buf()
local job = vim.b.terminal_job_id
assert(vim.bo.buftype == 'terminal' and job > 0)
assert(vim.fn.maparg('<C-g>', 't'):find('Codex', 1, true))
vim.cmd.Codex()
assert(#vim.fn.win_findbuf(buf) == 0)
assert(vim.fn.jobwait({ job }, 0)[1] == -1)
vim.cmd.Codex()
assert(vim.api.nvim_get_current_buf() == buf and vim.b.terminal_job_id == job)
vim.fn.jobstop(job)
assert(vim.wait(3000, function() return #vim.fn.win_findbuf(buf) == 0 end))
vim.cmd.Codex()
assert(vim.api.nvim_get_current_buf() ~= buf)
local restarted_buf = vim.api.nvim_get_current_buf()
vim.fn.jobstop(vim.b.terminal_job_id)
assert(vim.wait(3000, function() return #vim.fn.win_findbuf(restarted_buf) == 0 end))

local notify = vim.notify
local warning
vim.notify = function(msg) warning = msg end
edit()
assert(warning and vim.bo.buftype ~= 'terminal')
vim.notify = notify

vim.api.nvim_buf_set_name(0, vim.fn.tempname() .. ' file with "quotes".lua')
local path = vim.api.nvim_buf_get_name(0)
edit()
local edit_job = vim.b.terminal_job_id
assert(vim.wait(3000, function() return #sent == 1 end))
assert(vim.deep_equal(sent[1], { edit_job, ('\27[200~Edit %q: \27[201~'):format(path) }))

vim.cmd.Codex()
vim.api.nvim_buf_set_name(0, vim.fn.tempname() .. '.lua')
local second_path = vim.api.nvim_buf_get_name(0)
edit()
assert(vim.b.terminal_job_id == edit_job)
assert(vim.deep_equal(sent[2], { edit_job, ('\27[200~Edit %q: \27[201~'):format(second_path) }))
vim.fn.jobstop(edit_job)
vim.api.nvim_chan_send = chan_send
vim.fn.jobstart = jobstart
print('Codex terminal: toggle, restart, and unsent file drafts OK')
