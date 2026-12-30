local M = {}
local runtimes = {
  ['.nvmrc'] = 'node',
  ['.node-version'] = 'node',
  ['.python-version'] = 'python',
  ['.go-version'] = 'go',
}
local urls = {
  node = 'https://nodejs.org/dist/index.json',
  python = 'https://raw.githubusercontent.com/actions/python-versions/main/versions-manifest.json',
  go = 'https://go.dev/dl/?mode=json',
}

local function command(spec, name)
  local host = spec.host
  if host == 'github.com' then
    return { 'gh', 'api', '--hostname', host, 'repos/' .. name .. '/tags?per_page=100' }
  end
  if host == 'gitlab.com' then
    return {
      'glab',
      'api',
      '--hostname',
      host,
      'projects/' .. name:gsub('/', '%%2F') .. '/repository/tags?per_page=100',
    }
  end
  if host == 'gomod' then
    return { 'go', 'list', '-m', '-f', '{{.Version}}', name .. '@latest' }
  elseif host == 'npm' then
    return { 'npm', 'view', '--ignore-scripts', name, 'version' }
  end
  local url = urls[host] or ('https://pypi.org/pypi/' .. name .. '/json')
  if host == 'composer' then
    url = 'https://repo.packagist.org/p2/' .. name .. '.json'
  end
  if host == 'docker' then
    url = 'https://hub.docker.com/v2/repositories/' .. name .. '/tags?page_size=100&name=' .. spec.suffix
  elseif host == 'ghcr' then
    url = 'https://ghcr.io/token?service=ghcr.io&scope=repository:' .. name .. ':pull'
  end
  return { 'curl', '-qfsSL', '--max-time', '12', url }
end

local function numeric(v)
  return type(v) == 'string' and (v:match('^%d+$') or v:match('^%d+%.%d+$') or v:match('^%d+%.%d+%.%d+$'))
end

function M.allowed(v, spec)
  if not numeric(v) then
    return false
  end
  return not spec.upper or vim.version.lt(v, spec.upper) or (spec.inclusive and vim.version.eq(v, spec.upper))
end

local function latest(raw, spec, name)
  local best
  local function consider(v)
    if M.allowed(v, spec) and (not best or vim.version.gt(v, best)) then
      best = v
    end
  end
  if spec.host ~= 'gomod' and spec.host ~= 'npm' then
    local ok, data = pcall(vim.json.decode, raw)
    if not ok or type(data) ~= 'table' then
      return
    end
    if spec.host == 'docker' or spec.host == 'ghcr' then
      local tags = spec.host == 'ghcr' and data.tags or data.results
      if type(tags) ~= 'table' then
        return
      end
      for _, tag in ipairs(tags) do
        local label = type(tag) == 'table' and tag.name or tag
        if type(label) == 'string' then
          local prefix, version, suffix = label:match('^(v?)([%d.]+)(.*)$')
          if version and prefix .. version:gsub('%d+', 'N') .. suffix == spec.shape then
            consider(version)
          end
        end
      end
    elseif spec.host == 'composer' then
      if type(data.packages) ~= 'table' or type(data.packages[name]) ~= 'table' then
        return
      end
      for _, release in ipairs(data.packages[name]) do
        if type(release.version) == 'string' then
          consider((release.version:gsub('^v', '')))
        end
      end
    elseif spec.host == 'github.com' or spec.host == 'gitlab.com' then
      for _, tag in ipairs(data) do
        if type(tag.name) == 'string' then
          consider((tag.name:gsub('^v', '')))
        end
      end
    elseif spec.host == 'pypi' then
      if type(data.info) == 'table' then
        consider(data.info.version)
      end
    else
      for _, item in ipairs(data) do
        if type(item) == 'table' and item.stable ~= false and type(item.version) == 'string' then
          consider((item.version:gsub('^go', ''):gsub('^v', '')))
        end
      end
    end
  else
    consider((raw:gsub('^v', '')))
  end
  return best
end

function M.suggestion(best, spec, ref)
  if not best then
    return
  end
  if spec.short then
    if ref:match('^%d+$') then
      best = best:match('^%d+')
    elseif ref:match('^%d+%.%d+$') then
      best = best:match('^%d+%.%d+')
    end
  end
  if best and not vim.version.lt(best, ref) then
    return best
  end
end

-- Bound subprocesses even when a manifest lists hundreds of indirect dependencies.
local queue, running = {}, 0
local function pump()
  while running < 4 and #queue > 0 do
    local job = table.remove(queue, 1)
    if job.active() then
      running = running + 1
      local ok = pcall(
        vim.system,
        job.cmd,
        job.opts,
        vim.schedule_wrap(function(res)
          running = running - 1
          pump()
          job.done(res)
        end)
      )
      if not ok then
        running = running - 1
      end
    end
  end
end

local cache = {}
function M.fetch(spec, name, dir, active, done)
  local key = table.concat({ dir, spec.host, name, spec.shape or '', spec.upper or '', tostring(spec.inclusive) }, '\0')
  local cached = cache[key]
  if cached and os.time() - cached.time < 300 then
    done({ code = 0, stdout = cached.version })
    return
  end
  local cmd = command(spec, name)
  if vim.fn.executable(cmd[1]) == 0 then
    return
  end
  local opts = { text = true, timeout = 15000, cwd = dir, env = { GOTOOLCHAIN = 'local', GIT_TERMINAL_PROMPT = '0' } }
  local function complete(res)
    if res.code == 0 then
      res.stdout = latest(vim.trim(res.stdout or ''), spec, name)
      if res.stdout then
        cache[key] = { time = os.time(), version = res.stdout }
      end
    end
    done(res)
  end
  local function list_tags(res)
    local ok, data = pcall(vim.json.decode, res.stdout or '')
    if res.code ~= 0 or not ok or type(data) ~= 'table' or type(data.token) ~= 'string' or data.token:find('[%c]') then
      return
    end
    opts.stdin = 'Authorization: Bearer ' .. data.token .. '\n'
    local list = { 'curl', '-qfsS', '--max-time', '12', '-H', '@-', 'https://ghcr.io/v2/' .. name .. '/tags/list' }
    table.insert(queue, { cmd = list, opts = opts, active = active, done = complete })
    pump()
  end
  table.insert(queue, { cmd = cmd, opts = opts, active = active, done = spec.host == 'ghcr' and list_tags or complete })
  pump()
end

local function unquote(s)
  return s:match('^"(.*)"$') or s:match('^\'(.*)\'$') or s
end

local function swift(buf, add)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local source = table.concat(lines, '\n')
  for start, call in source:gmatch('()%.package%s*(%b())') do
    local host, repo = call:match('url%s*:%s*"https://([%w.]+)/([%w_./-]+)"')
    if host == 'github.com' or host == 'gitlab.com' then
      local prefix = source:sub(1, start - 1)
      local arg, version = call:match('from%s*:%s*"()([%d.]+)"')
      if not arg then
        arg, version = call:match('exact%s*:%s*"()([%d.]+)"')
      end
      if not arg then
        arg, version = call:match('%.exact%s*%(%s*"()([%d.]+)"')
      end
      if arg and not prefix:match('//[^\n]*$') then
        local offset = source:find('(', start, true) + arg - 2
        local before = source:sub(1, offset)
        local _, line = before:gsub('\n', '')
        add(host, repo:gsub('%.git$', ''), version, line, #before:match('[^\n]*$'))
      end
    end
  end
end

function M.image(image, row, col, check)
  local name, prefix, pos, ref, suffix = image:match('^([%w_./-]+):(v?)()([%d.]+)([%w_.-]*)$')
  if name and numeric(ref) and (suffix == '' or suffix:match('^%-')) then
    local host = name:match('^ghcr%.io/') and 'ghcr' or 'docker'
    name = name:gsub('^docker%.io/', ''):gsub('^ghcr%.io/', '')
    if not name:find('/') then
      name = 'library/' .. name
    end
    if name:match('^[%w_-]+/[%w_][%w_.-]*$') then
      local shape = prefix .. ref:gsub('%d+', 'N') .. suffix
      check(host, name, ref, row, col, col + pos - 1 + #ref, { host = host, shape = shape, suffix = suffix })
    end
  end
end

local function images(buf, compose, check)
  for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
    local start, image
    if compose then
      start, image = line:match([=[^%s*image:%s*["']?()([^"'%s]+)]=])
    else
      local head = line:match('^[%s]*[Ff][Rr][Oo][Mm]%s+')
      if head then
        local platform = line:match('^%-%-platform=%S+%s+', #head + 1) or ''
        start, image = line:match('()(%S+)', #head + #platform + 1)
      end
    end
    if image then
      M.image(image, i - 1, start - 1, check)
    end
  end
end

function M.scan(buf, file, check)
  local function add(host, name, value, row, col, short, first)
    local op, start, ref, tail = value:match('^%s*([~^>=]*)%s*v?()(%d+[%d.]*)(.*)$')
    if not numeric(ref) or not vim.tbl_contains({ '', '==', '=', '>=', '~', '^', '~=' }, op) then
      return
    end
    local limit, upper = tail:match('^%s*,?%s*(<=?)%s*([%d.]+)%s*$')
    if not tail:match('^%s*$') and not numeric(upper) then
      return
    end
    local offset = col + start - 1
    check(
      host,
      name,
      ref,
      row,
      first or col,
      offset + #ref,
      { host = host, short = short, upper = upper, inclusive = limit == '<=' }
    )
  end
  local function requirement(value, row, col)
    local name, start = value:match('^%s*([%w_.-]+)%[.-%]%s*()')
    if not name then
      name, start = value:match('^%s*([%w_.-]+)%s*()')
    end
    if name and value:sub(start):match('^[=~>]') then
      add('pypi', name, value:sub(start):match('^[^;#]*'), row, col + start - 1, false, col)
    end
  end
  if file == 'Package.swift' then
    return swift(buf, add)
  end
  if file:match('^Dockerfile') or file:match('^Containerfile') or file:match('compose.*%.ya?ml$') then
    return images(buf, file:match('%.ya?ml$'), check)
  end
  if runtimes[file] then
    local host = runtimes[file]
    return add(host, host, vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1], 0, 0, true)
  elseif file:match('^requirements') then
    for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
      requirement(line, i - 1, 0)
    end
    return
  end
  local lang = file:match('%.json$') and 'json' or file == 'pyproject.toml' and 'toml' or 'gomod'
  local parser = vim.treesitter.get_parser(buf, lang, { error = false })
  if not parser then
    return
  end
  local tree = parser:parse()[1]
  if not tree then
    return
  end
  local function text(node)
    return unquote(vim.treesitter.get_node_text(node, buf))
  end
  local query = vim.treesitter.query.parse(
    lang,
    lang == 'gomod' and '[(go_version) (toolchain_name) (version)] @value' or '(string) @value'
  )
  for _, node in query:iter_captures(tree:root(), buf) do
    local parent = node:parent()
    local row, col = node:start()
    local value = text(node)
    if lang == 'gomod' then
      if node:type() == 'version' then
        local name = text(parent:named_child(0))
        if parent:type() == 'require_spec' and name:match('^[%w][%w_./-]+$') and value:match('^v') then
          add('gomod', name, value, row, col)
        end
      elseif node:type() == 'toolchain_name' then
        add('go', 'go', value:sub(3), row, col + 2)
      else
        add('go', 'go', value, row, col, true)
      end
    elseif lang == 'json' and parent:type() == 'pair' and parent:named_child(1) == node then
      local name = text(parent:named_child(0))
      local outer = parent:parent():parent()
      local group = outer:type() == 'pair' and text(outer:named_child(0))
      if file == 'composer.json' then
        if (group == 'require' or group == 'require-dev') and name:match('^[%w_-]+/[%w_.-]+$') then
          add('composer', name, value, row, col + 1, false, select(2, parent:start()))
        end
      elseif group == 'engines' and name == 'node' then
        add('node', 'node', value, row, col + 1, true)
      elseif not group and name == 'packageManager' then
        local manager, version = value:match('^([%w-]+)@(.+)$')
        if manager and manager:match('^%w') then
          add('npm', manager, version, row, col + 2 + #manager)
        end
      elseif
        vim.tbl_contains({ 'dependencies', 'devDependencies', 'peerDependencies', 'optionalDependencies' }, group)
        and (name:match('^[%w_][%w_.-]*$') or name:match('^@[%w_.-]+/[%w_.-]+$'))
      then
        add('npm', name, value, row, col + 1, false, select(2, parent:start()))
      end
    elseif lang == 'toml' then
      local pair = parent:type() == 'array' and parent:parent() or parent
      if pair:type() == 'pair' and pair:parent():type() == 'table' then
        local section, key = text(pair:parent():named_child(0)), text(pair:named_child(0))
        if section:match('^tool%.poetry%..*dependencies$') and key:match('^[%w_.-]+$') then
          add(key == 'python' and 'python' or 'pypi', key, value, row, col + 1, key == 'python')
        elseif section == 'project' and key == 'requires-python' then
          add('python', 'python', value, row, col + 1, true)
        elseif
          (section == 'project' and key == 'dependencies')
          or section == 'project.optional-dependencies'
          or section == 'dependency-groups'
          or (section == 'build-system' and key == 'requires')
        then
          requirement(value, row, col + 1)
        end
      end
    end
  end
end
return M
