---@type vim.lsp.Config
-- GitHub Actions Language Server: detecta versiones desactualizadas de actions,
-- provee completion de action inputs/outputs y validación de sintaxis del workflow.
-- Se activa solo en archivos bajo .github/workflows/.
return {
  cmd = { vim.fn.expand('~/.local/share/nvim-lsp/gh-actions-ls/node_modules/.bin/gh-actions-language-server'), '--stdio' },
  filetypes = { 'yaml' },
  root_dir = function(bufnr, cb)
    local fname = vim.api.nvim_buf_get_name(bufnr)
    if not fname:match('%.github[/\\]workflows[/\\]') then
      return
    end
    local root = vim.fs.root(bufnr, { '.github', '.git' })
    if root then
      cb(root)
    end
  end,
  before_init = function(params, config)
    local remote = vim.system(
      { 'git', '-C', config.root_dir, 'remote', 'get-url', 'origin' },
      { text = true }
    ):wait()
    local url = vim.trim(remote.stdout or '')
    local owner, name = url:match('^git@github%.com:([^/]+)/([^/]+)$')
    if not owner then
      owner, name = url:match('^https://github%.com/([^/]+)/([^/]+)$')
    end
    params.initializationOptions.repos = {
      {
        workspaceUri = vim.uri_from_fname(config.root_dir .. '/'),
        owner = owner or '',
        name = name and name:gsub('%.git$', '') or '',
      },
    }
  end,
  handlers = {
    -- The server delegates reads of local reusable workflows to the editor.
    ['actions/readFile'] = function(_, result, ctx)
      if
        type(result) ~= 'table'
        or type(result.path) ~= 'string'
        or not vim.startswith(result.path, 'file://')
      then
        return nil
      end

      local client = vim.lsp.get_client_by_id(ctx.client_id)
      local root = client and client.root_dir and vim.uv.fs_realpath(client.root_dir)
      local path = vim.uv.fs_realpath(vim.uri_to_fname(result.path))
      if not root or not path or not vim.fs.relpath(root, path) then
        return nil
      end

      local stat = vim.uv.fs_stat(path)
      local file = stat and stat.type == 'file' and io.open(path, 'rb')
      if not file then
        return nil
      end
      local content = file:read('*a')
      file:close()
      return content
    end,
  },
  -- sessionToken: leído de gh CLI para no hardcodear el token.
  init_options = {
    sessionToken = vim.fn.system('gh auth token 2>/dev/null'):gsub('%s+$', ''),
  },
  settings = {
    ['github-actions'] = {
      workflows = { enabled = true },
    },
  },
}
