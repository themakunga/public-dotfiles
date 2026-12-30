local M = {}

local descriptions = {
  a = 'Add to project dictionary',
  A = 'Add to global dictionary',
  f = 'Choose correction',
  F = 'Apply first correction',
  o = 'Ignore in this project',
  O = 'Ignore in all projects',
}

local mappings = { csa = 'a', caA = 'A', csf = 'f', csF = 'F', cso = 'o', csO = 'O' }

local function path(key, client)
  local name = key == 'o' and vim.fn.sha256(client.root_dir) or (key == 'A' and 'words' or 'ignore')
  return vim.fn.stdpath('data') .. '/cspell/' .. name .. '.txt'
end

function M.refresh(client)
  local function read(key)
    local file = path(key, client)
    return vim.fn.filereadable(file) == 1 and vim.fn.readfile(file) or {}
  end
  local settings = client.settings.cSpell
  settings.words = read('A')
  settings.ignoreWords = vim.list_extend(read('O'), read('o'))
  client:notify('_notifyConfigChange', { { settings.trustedWorkspace == true } })
end

local function add_project_word(client, word)
  local file = client.root_dir .. '/' .. client.config.cspell_file
  local stat = vim.uv.fs_lstat(file)
  if not stat or stat.type ~= 'file' or file:match('%.[cm]?[jt]s$') then
    return vim.notify('CSpell needs a regular, non-executable configuration file', vim.log.levels.WARN)
  end
  local cache = vim.env.PRE_COMMIT_HOME or (vim.env.XDG_CACHE_HOME or vim.fn.expand('~/.cache')) .. '/pre-commit'
  local pattern = 'repo*/node_env-*/lib/node_modules/cspell*/node_modules/cspell-config-lib/dist/index.js'
  local libraries = vim.fn.globpath(cache, pattern, false, true)
  table.sort(libraries, function(a, b)
    return vim.fn.getftime(a) > vim.fn.getftime(b)
  end)
  if not libraries[1] or vim.fn.executable('node') == 0 then
    return vim.notify('Adding project words requires Node and the cached CSpell pre-commit hook', vim.log.levels.ERROR)
  end
  local buf = vim.fn.bufadd(file)
  vim.fn.bufload(buf)
  if vim.bo[buf].modified or vim.bo[buf].readonly then
    return vim.notify('CSpell configuration has unsaved changes or is read-only', vim.log.levels.WARN)
  end
  local script = [[
    import { readFileSync } from 'node:fs'
    const [lib, uri, word] = process.argv.slice(1)
    const writer = (await import(lib)).createReaderWriter([], [], {
      readFile: async url => ({ url, content: readFileSync(0, 'utf8') }),
      writeFile: async file => { process.stdout.write(file.content); return file }
    })
    const config = await writer.readConfig(new URL(uri))
    if (!config.settings.words?.includes(word)) await writer.writeConfig(config.addWords([word]))
  ]]
  local cmd =
    { 'node', '--input-type=module', '-e', script, vim.uri_from_fname(libraries[1]), vim.uri_from_fname(file), word }
  local original = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
  local result = vim.system(cmd, { text = true, stdin = original }):wait(5000)
  if result.code ~= 0 then
    return vim.notify('Could not update CSpell words in ' .. file, vim.log.levels.ERROR)
  end
  if result.stdout ~= '' then
    if vim.bo[buf].modified or original ~= table.concat(vim.fn.readfile(file), '\n') then
      return vim.notify('CSpell configuration changed on disk. Reload it first.', vim.log.levels.WARN)
    end
    local lines = vim.split(result.stdout:gsub('\n$', ''), '\n', { plain = true })
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.api.nvim_buf_call(buf, function()
      vim.cmd('silent write')
    end)
  end
  M.refresh(client)
end

local function remember(client, key, word)
  if key == 'a' then
    return add_project_word(client, word)
  end
  local file = path(key, client)
  if vim.fn.filereadable(file) == 0 or not vim.list_contains(vim.fn.readfile(file), word) then
    if vim.fn.writefile({ word }, file, 'ap') ~= 0 then
      return vim.notify('Cannot write CSpell dictionary', vim.log.levels.ERROR)
    end
  end
  for _, other in ipairs(vim.lsp.get_clients({ name = 'cspell_ls' })) do
    if key ~= 'o' or other.root_dir == client.root_dir then
      M.refresh(other)
    end
  end
end

local function run(key, diagnostic)
  local lsp = diagnostic and vim.tbl_get(diagnostic, 'user_data', 'lsp')
  local word = lsp and vim.tbl_get(lsp, 'data', 'text')
  if not word or diagnostic.source ~= 'cSpell' then
    return vim.notify('Select a CSpell diagnostic', vim.log.levels.INFO)
  end
  local buf = diagnostic.bufnr
  local client = vim.api.nvim_buf_is_loaded(buf) and vim.lsp.get_clients({ name = 'cspell_ls', bufnr = buf })[1]
  local line = client and vim.api.nvim_buf_get_lines(buf, diagnostic.lnum, diagnostic.lnum + 1, false)[1]
  if not line or line:sub(diagnostic.col + 1, diagnostic.end_col) ~= word then
    return vim.notify('CSpell diagnostic is stale', vim.log.levels.WARN)
  end
  if key ~= 'f' and key ~= 'F' then
    return remember(client, key, word)
  end
  local params = {
    textDocument = vim.lsp.util.make_text_document_params(buf),
    range = lsp.range,
    context = { diagnostics = { lsp } },
  }
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  client:request('textDocument/codeAction', params, function(err, actions)
    if err then
      return vim.notify(err.message, vim.log.levels.ERROR)
    end
    local fixes = vim.tbl_filter(function(action)
      return action.command and action.command.command == 'cSpell.editText'
    end, actions or {})
    local function apply(action)
      if not action then
        return
      end
      if not vim.api.nvim_buf_is_loaded(buf) or vim.api.nvim_buf_get_changedtick(buf) ~= tick then
        return vim.notify('CSpell correction is stale', vim.log.levels.WARN)
      end
      client:exec_cmd(action.command, { bufnr = buf })
    end
    if not fixes[1] then
      vim.notify('No CSpell suggestions for ' .. word, vim.log.levels.INFO)
    elseif key == 'F' then
      apply(fixes[1])
    else
      vim.ui.select(fixes, {
        prompt = 'Replace ' .. word,
        format_item = function(action)
          return action.title
        end,
      }, apply)
    end
  end, buf)
end

function M.attach(_, buf)
  for lhs, key in pairs(mappings) do
    vim.keymap.set('n', '<leader>' .. lhs, function()
      local row, col = unpack(vim.api.nvim_win_get_cursor(0))
      for _, d in ipairs(vim.diagnostic.get(buf, { lnum = row - 1 })) do
        if d.source == 'cSpell' and d.col <= col and col < d.end_col then
          return run(key, d)
        end
      end
      vim.notify('Place the cursor on a CSpell diagnostic', vim.log.levels.INFO)
    end, { buffer = buf, desc = 'CSpell: ' .. descriptions[key] })
  end
end

function M.trouble_keys()
  local trouble = {}
  for lhs, key in pairs(mappings) do
    trouble['<leader>' .. lhs] = {
      desc = 'CSpell: ' .. descriptions[key],
      action = function(_, ctx)
        run(key, ctx.item and ctx.item.source == 'diagnostics' and ctx.item.item)
      end,
    }
  end
  return trouble
end

return M
