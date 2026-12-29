local M = {}

local text = vim.treesitter.get_node_text

local function fields(body, buf)
  local result = {}
  for node in body:iter_children() do
    if node:type() == 'attribute' or node:type() == 'object_elem' then
      local key = text(node:named_child(0), buf):gsub('"', '')
      local value = node:named_child(1)
      if value and text(value, buf):match('^"[^"\n]*"$') then
        result[key] = value
      end
    end
  end
  return result
end

local function git_module(buf, check, node)
  local source = text(node, buf):sub(2, -2)
  local start, finish, ref = source:find('[?&]ref=(v?%d+%.%d+%.%d+)')
  if not ref or not (finish == #source or source:sub(finish + 1, finish + 1) == '&') then
    return
  end
  local url = source:gsub('^git::', ''):gsub('^https://', ''):gsub('^ssh://git@', '')
  local host, slug = url:match('^([%w.]+)/([^?]+)')
  if host ~= 'github.com' and host ~= 'gitlab.com' then
    return
  end
  slug = (slug:match('^(.-)//') or slug):gsub('%.git$', '')
  local row, col = node:start()
  check(host, slug, ref, row, col + start, col + 1 + finish)
end

local function dependency(buf, check, registry, kind, attrs)
  if not attrs.source or not attrs.version then
    return
  end
  local source = text(attrs.source, buf):sub(2, -2)
  local host, address = source:match('^([%w.]+)/(.+)$')
  if host == 'registry.terraform.io' or host == 'registry.opentofu.org' then
    registry, source = host, address
  end
  source = source:match('^(.-)//') or source
  local pattern = kind == 'providers' and '^[%w_-]+/[%w_-]+$' or '^[%w_-]+/[%w_-]+/[%w_-]+$'
  if source:match(pattern) then
    check(registry, source, attrs.version, kind)
  end
end

function M.scan(buf, check)
  local path = vim.api.nvim_buf_get_name(buf)
  local file = vim.fs.basename(path)
  local tofu = file:match('%.tofu$') or file == '.opentofu-version' or file == '.tofu-version'
  if file:match('%.tf$') then
    require('core.terraform')('tofu_ls')(buf, function()
      tofu = true
    end)
  end
  local engine = tofu and 'opentofu/opentofu' or 'hashicorp/terraform'
  local registry = tofu and 'registry.opentofu.org' or 'registry.terraform.io'
  local function version(host, slug, node, kind)
    local value = node and text(node, buf) or vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
    local row, col = 0, 0
    if node then
      row, col = node:start()
      value = value:sub(2, -2)
      col = col + 1
    end
    local op, start, ref, suffix = value:match('^%s*([~>=]*)%s*()(%d+[%d.]*)(.*)$')
    if not ref or not (op == '' or op == '=' or op == '~>' or op == '>=') then
      return
    end
    local limit, upper = suffix:match('^%s*,%s*(<=?)%s*([%d.]+)%s*$')
    if not limit and not suffix:match('^%s*$') then
      return
    end
    if not M.allowed(ref, {}) or (upper and not M.allowed(upper, {})) then
      return
    end
    local offset = col + start - 1
    check(host, slug, ref, row, offset, offset + #ref, { kind = kind, upper = upper, limit = limit, op = op })
  end
  if file:match('%-version$') then
    return version('github.com', engine)
  end
  local parser = vim.treesitter.get_parser(buf, 'terraform', { error = false })
  if not parser then
    return
  end
  local tree = parser:parse()[1]
  if not tree then
    return
  end
  local query = vim.treesitter.query.parse(
    'terraform',
    [[
    (config_file (body (block (identifier) @name (body) @body)))
  ]]
  )
  for _, match in query:iter_matches(tree:root(), buf) do
    local name, body = text(match[1][1], buf), match[2][1]
    if name == 'module' then
      local attrs = fields(body, buf)
      if attrs.source and not attrs.version then
        git_module(buf, check, attrs.source)
      else
        dependency(buf, version, registry, 'modules', attrs)
      end
    elseif name == 'terraform' then
      local required = fields(body, buf).required_version
      if required then
        version('github.com', engine, required)
      end
      local providers = vim.treesitter.query.parse(
        'terraform',
        [[
        (block (identifier) @_name
          (body (attribute (expression (collection_value (object) @provider))))
          (#eq? @_name "required_providers"))
      ]]
      )
      for id, node in providers:iter_captures(body, buf) do
        if providers.captures[id] == 'provider' then
          dependency(buf, version, registry, 'providers', fields(node, buf))
        end
      end
    end
  end
end

function M.latest(raw, constraint)
  local latest
  if constraint.kind then
    local ok, data = pcall(vim.json.decode, raw)
    if not ok or type(data) ~= 'table' then
      return
    end
    if constraint.kind == 'modules' then
      if type(data.modules) ~= 'table' then
        return
      end
      data = data.modules[1]
    end
    if type(data) ~= 'table' or type(data.versions) ~= 'table' then
      return
    end
    for _, entry in ipairs(data.versions) do
      local v = type(entry) == 'table' and entry.version
      if
        type(v) == 'string'
        and v:match('^%d+%.%d+%.%d+$')
        and M.allowed(v, constraint)
        and (not latest or vim.version.gt(v, latest))
      then
        latest = v
      end
    end
  else
    latest = raw:match('^v?(%d+%.%d+%.%d+)$')
  end
  if latest and M.allowed(latest, constraint) then
    return latest
  end
end

function M.allowed(v, constraint)
  if not v:match('^%d+%.%d+%.%d+$') and not v:match('^%d+%.%d+$') then
    return false
  end
  if not constraint.upper then
    return true
  end
  return vim.version.lt(v, constraint.upper) or (constraint.limit == '<=' and vim.version.eq(v, constraint.upper))
end

return M
