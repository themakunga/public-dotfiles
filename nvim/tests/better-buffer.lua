-- Run from nvim/: nvim --headless -u NONE -i NONE -l tests/better-buffer.lua
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--clean', '-i', 'NONE' }, { rpc = true })
assert(child > 0)
local function request(method, ...)
  return vim.rpcrequest(child, method, ...)
end
local function lua(code, ...)
  return request('nvim_exec_lua', code, { ... })
end

request('nvim_ui_attach', 80, 24, {})
lua(
  [[
  CMD = { aucmd = function(name, definitions)
    local group = vim.api.nvim_create_augroup(name, { clear = true })
    for _, definition in ipairs(definitions) do
      local event = definition.event
      definition.event = nil
      definition.group = group
      vim.api.nvim_create_autocmd(event, definition)
    end
  end }
  dofile(...).load()
]],
  vim.fn.getcwd() .. '/lua/commands/better_buffer.lua'
)

lua([[
  local lines = {}
  for i = 1, 100 do lines[i] = tostring(i) end
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
  vim.api.nvim_win_set_cursor(0, { 50, 0 })
  vim.cmd('normal! zt')
  vim.api.nvim_buf_set_mark(0, '"', 50, 0, {})
  local schedule = vim.schedule
  vim.schedule = function(callback) _G.pending_restore = callback end
  vim.api.nvim_exec_autocmds('BufReadPost', { buffer = 0 })
  vim.schedule = schedule
  assert(_G.pending_restore)
  _G.pending_restore()
  assert(vim.fn.line('w0') < 50, 'file cursor was not centered')
  local original = vim.api.nvim_get_current_win()
  vim.cmd('vnew')
  local other = vim.api.nvim_get_current_win()
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
  vim.api.nvim_win_set_cursor(other, { 50, 0 })
  vim.cmd('normal! zt')
  _G.pending_restore()
  assert(vim.fn.line('w0') == 50, 'another window was centered')
  vim.api.nvim_set_current_win(original)
]])
request('nvim_command', 'terminal cat')
request('nvim_input', 'i')
assert(
  vim.wait(2000, function()
    return request('nvim_get_mode').mode == 't'
  end),
  'terminal mode not entered'
)
local result = lua([[
  local ok, err = pcall(_G.pending_restore)
  return { ok = ok, error = tostring(err) }
]])
assert(result.ok, result.error)
assert(request('nvim_get_mode').mode == 't', 'terminal mode changed')
pcall(request, 'nvim_command', 'qa!')
vim.fn.jobwait({ child }, 2000)
print('Scheduled cursor restoration preserves terminal mode: OK')
