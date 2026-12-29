local M = {}

local ns = vim.api.nvim_create_namespace('gh_action_versions')

local function scalar(node, bufnr)
  local text = vim.treesitter.get_node_text(node, bufnr)
  return text:match('^"(.*)"$') or text:match('^\'(.*)\'$') or text
end

local function fields(mapping, bufnr)
  local result = {}
  for pair in mapping:iter_children() do
    if pair:type() == 'block_mapping_pair' then
      local key, value = pair:field('key')[1], pair:field('value')[1]
      if key and value then
        result[scalar(key, bufnr)] = value
      end
    end
  end
  return result
end

local function scan_packages(node, bufnr, check)
  local query = vim.treesitter.query.parse(
    'yaml',
    [[
    (block_mapping_pair key: (flow_node) @_key
      value: [
        (flow_node (flow_sequence (flow_node) @package))
        (block_node (block_sequence (block_sequence_item (flow_node) @package)))
      ]
      (#eq? @_key "additional_dependencies"))
  ]]
  )
  for id, item in query:iter_captures(node, bufnr) do
    if query.captures[id] == 'package' then
      local name, version = scalar(item, bufnr):match('^(.+)@(%d+%.%d+%.%d+)$')
      if name and (name:match('^[%w_][%w_.-]*$') or name:match('^@[%w_.-]+/[%w_.-]+$')) then
        check('npm', name, version, item)
      end
    end
  end
end

local function scan_yaml(bufnr, hooks, check)
  local parser = vim.treesitter.get_parser(bufnr, 'yaml', { error = false })
  if not parser then
    return
  end
  local tree = parser:parse()[1]
  if not tree then
    return
  end
  local query = vim.treesitter.query.parse(
    'yaml',
    [[
    (block_mapping_pair key: (flow_node) @_key
      value: (block_node [
        (block_sequence (block_sequence_item (block_node (block_mapping) @entry)))
        (block_mapping) @entry
      ])
      (#any-of? @_key "include" "repos"))
  ]]
  )
  for _, match in query:iter_matches(tree:root(), bufnr) do
    local key, entry = match[1][1], match[2][1]
    local kind = scalar(key, bufnr)
    local data = fields(entry, bufnr)
    if hooks and kind == 'repos' then
      scan_packages(entry, bufnr, check)
      if data.repo and data.rev then
        local url = scalar(data.repo, bufnr):gsub('/$', ''):gsub('%.git$', '')
        local host, slug = url:match('^https://([%w.]+)/(.+)$')
        if host == 'github.com' or host == 'gitlab.com' then
          check(host, slug, scalar(data.rev, bufnr), data.rev)
        end
      end
    elseif not hooks and kind == 'include' then
      if data.project and data.ref then
        check('gitlab.com', scalar(data.project, bufnr), scalar(data.ref, bufnr), data.ref)
      elseif data.component then
        local component = scalar(data.component, bufnr):gsub('^%$CI_SERVER_FQDN/', 'gitlab.com/')
        local slug, ref = component:match('^gitlab%.com/(.+)/[%w_.-]+@(.+)$')
        if slug then
          check('gitlab.com', slug, ref, data.component)
        end
      end
    end
  end
end

local function version_command(host, slug, hooks, constraint)
  if constraint and constraint.kind then
    local url = ('https://%s/v1/%s/%s/versions'):format(host, constraint.kind, slug)
    return { 'curl', '-qfsS', '--max-time', '10', url }
  end
  if host == 'npm' then
    return { 'npm', 'view', '--ignore-scripts', slug, 'version' }
  end
  if not slug:match('^[%w_.-]+/[%w_./-]+$') or slug:find('//', 1, true) then
    return
  end
  if host == 'gitlab.com' then
    local project = slug:gsub('/', '%%2F')
    return { 'glab', 'api', '--hostname', host, 'projects/' .. project .. '/repository/tags?per_page=1' }
  end
  if not slug:match('^[%w.-]+/[%w_.-]+$') then
    return
  end
  local endpoint = hooks and 'tags?per_page=1' or 'releases/latest'
  local filter = hooks and '.[0].name // empty' or '.tag_name // empty'
  return { 'gh', 'api', '--hostname', host, 'repos/' .. slug .. '/' .. endpoint, '--jq', filter }
end

local function update_version(targets, requested)
  local row, col = unpack(vim.api.nvim_win_get_cursor(0))
  row = row - 1
  local entries = targets[row] or {}
  local target
  for _, entry in ipairs(entries) do
    if #entries == 1 or (col >= entry.start and col < entry.finish) then
      target = entry
      break
    end
  end
  if not target then
    return vim.notify('Place the cursor on a versioned dependency', vim.log.levels.WARN)
  end
  if vim.api.nvim_get_current_line() ~= target.line then
    return vim.notify('Dependency changed. Save to refresh versions.', vim.log.levels.WARN)
  end
  local version = requested ~= '' and requested or target.latest
  if not version then
    return vim.notify('No version suggestion available', vim.log.levels.INFO)
  end
  if target.constraint then
    version = version:gsub('^v', '')
    if not require('core.terraform_versions').allowed(version, target.constraint) then
      return vim.notify('Invalid version or incompatible upper bound', vim.log.levels.WARN)
    end
  end
  if not version:match('^[%w_][%w_.+/-]*$') then
    return vim.notify('Invalid version', vim.log.levels.WARN)
  end
  if version == target.ref then
    return
  end
  vim.api.nvim_buf_set_text(0, row, target.finish - #target.ref, row, target.finish, { version })
  return true
end

local function scan_buffer(bufnr)
  local path = vim.api.nvim_buf_get_name(bufnr)
  local hooks = vim.fs.basename(path):match('^%.pre%-commit%-config%.ya?ml$')
  local gitlab = vim.fs.basename(path):match('^%.gitlab%-ci%.ya?ml$') or path:match('/%.gitlab/ci/')
  local file = vim.fs.basename(path)
  local terraform = file:match('%.tf$')
    or file:match('%.tofu$')
    or file == '.terraform-version'
    or file == '.opentofu-version'
    or file == '.tofu-version'
  if not terraform and not hooks and not gitlab and not path:match('%.github[/\\]workflows[/\\]') then
    return
  end
  vim.diagnostic.reset(ns, bufnr)
  local scan = (vim.b[bufnr].gh_versions_scan or 0) + 1
  vim.b[bufnr].gh_versions_scan = scan
  local diags, by_row = {}, {}
  local targets = {}
  local desc = 'Update dependency version under cursor'
  vim.api.nvim_buf_create_user_command(bufnr, 'UpdateVersion', function(opts)
    if update_version(targets, opts.args) == true then
      scan_buffer(bufnr)
    end
  end, { nargs = '?', desc = desc })
  vim.keymap.set('n', '<leader>U', '<Cmd>UpdateVersion<CR>', { buffer = bufnr, desc = desc })

  local function check(host, slug, ref, row, start, finish, constraint)
    if ref == '' or ref:find('$', 1, true) then
      return
    end
    local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1]
    if line:sub(finish - #ref + 1, finish) ~= ref then
      return
    end
    local target = { line = line, start = start, finish = finish, ref = ref, constraint = constraint }
    targets[row] = targets[row] or {}
    table.insert(targets[row], target)
    local cmd = version_command(host, slug, hooks or (terraform and not constraint), constraint)
    if not cmd or vim.fn.executable(cmd[1]) == 0 then
      return
    end
    vim.system(
      cmd,
      { text = true },
      vim.schedule_wrap(function(res)
        if res.code ~= 0 or not vim.api.nvim_buf_is_loaded(bufnr) or scan ~= vim.b[bufnr].gh_versions_scan then
          return
        end
        local latest = vim.trim(res.stdout or '')
        if constraint then
          latest = require('core.terraform_versions').latest(latest, constraint)
        elseif host == 'gitlab.com' then
          local ok, tags = pcall(vim.json.decode, latest)
          if not ok or type(tags) ~= 'table' or type(tags[1]) ~= 'table' then
            return
          end
          latest = tags[1].name
        end
        if type(latest) ~= 'string' or latest == '' then
          return
        end
        if terraform and not constraint then
          local tag = latest:match('^v?(%d+%.%d+%.%d+)$')
          if not tag or vim.version.lt(tag, (ref:gsub('^v', ''))) then
            return
          end
        end
        local major = not terraform and not hooks and not gitlab and ref:match('^v(%d+)$')
        local tracks = major and major == latest:match('^v(%d+)%.%d+%.%d+$')
        local suggestion = latest
        if constraint then
          if vim.version.lt(latest, ref) then
            return
          end
          if constraint.op == '~>' and ref:match('^%d+%.%d+$') then
            -- Keep the minor precision so ~> continues to allow the whole major series.
            suggestion = latest:match('^%d+%.%d+')
            tracks = suggestion == ref
          end
        end
        local current = tracks or latest == ref
        if not current then
          target.latest = suggestion
        end
        local diagnostic = {
          lnum = row,
          col = 0,
          severity = current and vim.diagnostic.severity.INFO or vim.diagnostic.severity.WARN,
          source = 'gh-versions',
          message = tracks and constraint and ('✓ %s@%s tracks %s'):format(slug, ref, latest)
            or tracks and ('✓ %s@%s tracks the latest major'):format(slug, ref)
            or current and ('✓ %s@%s is latest'):format(slug, ref)
            or ('⬆ %s: %s → %s'):format(slug, ref, suggestion),
        }
        -- Neovim displays only the last virtual text message on each line.
        local previous = by_row[row]
        if previous then
          previous.message = previous.message .. '  ' .. diagnostic.message
          previous.severity = math.min(previous.severity, diagnostic.severity)
        else
          by_row[row] = diagnostic
          table.insert(diags, diagnostic)
        end
        vim.diagnostic.set(ns, bufnr, diags)
      end)
    )
  end

  if terraform then
    return require('core.terraform_versions').scan(bufnr, check)
  end
  if hooks or gitlab then
    return scan_yaml(bufnr, hooks, function(host, slug, ref, node)
      local row, start = node:start()
      local text = vim.treesitter.get_node_text(node, bufnr)
      if text:find('\n') then
        return
      end
      local finish = start + #text - (text:match([=[["']$]=]) and 1 or 0)
      check(host, slug, ref, row, start, finish)
    end)
  end
  for i, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    local start, finish, slug, ref = line:find([=[^%s*%-?%s*uses:%s+["']?([%w.-]+/[%w_.-]+)@([%w_./+-]+)]=])
    if slug then
      check('github.com', slug, ref, i - 1, start - 1, finish)
    end
  end
end

M.plugin = function()
  vim.diagnostic.config({
    signs = {
      text = {
        [vim.diagnostic.severity.INFO] = '✓',
        [vim.diagnostic.severity.WARN] = '⬆',
      },
    },
    virtual_text = {
      format = function(d)
        return d.message
      end,
      prefix = '',
    },
    underline = false,
  }, ns)

  vim.api.nvim_create_augroup('gh-action-versions', { clear = true })
  vim.api.nvim_create_autocmd({ 'BufReadPost', 'BufWritePost' }, {
    group = 'gh-action-versions',
    pattern = { '*.yml', '*.yaml', '*.tf', '*.tofu', '.terraform-version', '.opentofu-version', '.tofu-version' },
    callback = function(args)
      scan_buffer(args.buf)
    end,
  })
end

return M
