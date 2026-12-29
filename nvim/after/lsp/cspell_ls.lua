local config_files = {
  'cspell.json',
  '.cspell.json',
  'cSpell.json',
  '.cSpell.json',
  'cspell.jsonc',
  '.cspell.jsonc',
  'cspell.yaml',
  '.cspell.yaml',
  'cspell.yml',
  '.cspell.yml',
}
for _, extension in ipairs({ 'json', 'jsonc', 'yaml', 'yml', 'js', 'cjs', 'mjs', 'ts', 'cts', 'mts', 'toml' }) do
  config_files[#config_files + 1] = 'cspell.config.' .. extension
  config_files[#config_files + 1] = '.cspell.config.' .. extension
end

-- pre-commit installs dictionaries outside the project's Node resolution path.
local function dictionary_env()
  local cache = vim.env.PRE_COMMIT_HOME or (vim.env.XDG_CACHE_HOME or vim.fn.expand('~/.cache')) .. '/pre-commit'
  local pattern = 'repo*/node_env-*/lib/node_modules/@cspell/dict-es-es/cspell-ext.json'
  local newest, modules = -1, nil
  for _, file in ipairs(vim.fn.globpath(cache, pattern, false, true)) do
    local dir = vim.fn.fnamemodify(file, ':h:h:h')
    local time = vim.fn.getftime(file)
    if time > newest and vim.fn.filereadable(dir .. '/cspell-cli/package.json') == 1 then
      newest, modules = time, dir
    end
  end
  if modules then
    return { NODE_PATH = vim.env.NODE_PATH and vim.env.NODE_PATH .. ':' .. modules or modules }
  end
end

---@type vim.lsp.Config
return {
  cmd = { 'cspell-language-server', '--stdio' },
  cmd_env = dictionary_env(),
  before_init = function(_, config)
    config.settings.cSpell.trustedWorkspace = false
    for _, name in ipairs(config_files) do
      if vim.fn.filereadable(config.root_dir .. '/' .. name) == 1 then
        if name:match('%.[cm]?[jt]s$') then
          -- Executable configs use Neovim's native file trust before CSpell loads them.
          config.settings.cSpell.trustedWorkspace = vim.secure.read(config.root_dir .. '/' .. name) ~= nil
        end
        return
      end
    end
  end,
  on_init = function(client)
    client:notify('_notifyConfigChange', { { client.config.settings.cSpell.trustedWorkspace == true } })
  end,
  settings = {
    cSpell = {
      checkOnlyEnabledFileTypes = false,
      spellCheckOnlyWorkspaceFiles = true,
      -- shortcut: edit dictionaries in the project config; add client commands when needed.
      hideAddToDictionaryCodeActions = true,
    },
  },
  handlers = {
    ['_onWorkspaceConfigForDocumentRequest'] = function()
      return { words = {}, ignoreWords = {} }
    end,
  },
  commands = {
    ['cSpell.editText'] = function(command, ctx)
      local uri, version, edits = unpack(command.arguments)
      local client = assert(vim.lsp.get_client_by_id(ctx.client_id))
      if vim.lsp.util.buf_versions[vim.uri_to_bufnr(uri)] > version then
        vim.notify('CSpell correction is stale; request code actions again.', vim.log.levels.WARN)
        return
      end
      vim.lsp.util.apply_workspace_edit({
        documentChanges = { { textDocument = { uri = uri, version = version }, edits = edits } },
      }, client.offset_encoding)
    end,
  },
  workspace_required = true,
  root_dir = function(bufnr, on_dir)
    -- A Git boundary prevents an unconfigured project inheriting a parent's opt-in.
    local root = vim.fs.root(bufnr, '.git')
      or vim.fs.root(bufnr, vim.list_extend(vim.deepcopy(config_files), { 'package.json' }))
    if not root then
      return
    end
    for _, name in ipairs(config_files) do
      if vim.fn.filereadable(root .. '/' .. name) == 1 then
        on_dir(root)
        return
      end
    end
    local package = root .. '/package.json'
    if vim.fn.filereadable(package) == 1 then
      local ok, data = pcall(function()
        return vim.json.decode(table.concat(vim.fn.readfile(package), '\n'))
      end)
      if ok and type(data) == 'table' and type(data.cspell) == 'table' then
        on_dir(root)
      end
    end
  end,
}
