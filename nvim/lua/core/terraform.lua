local function select_server(bufnr, root)
  local ft = vim.bo[bufnr].filetype
  if ft ~= 'terraform' and ft ~= 'terraform-vars' then
    return ft:match('^opentofu') and 'tofu_ls' or 'terraformls'
  end

  -- Default to OpenTofu unless the project explicitly pins Terraform.
  local opts = {
    path = vim.fs.dirname(vim.api.nvim_buf_get_name(bufnr)),
    upward = true,
    stop = vim.fs.dirname(root),
    type = 'file',
  }
  if vim.fs.find('.terraform-version', opts)[1] then
    local tofu = vim.fs.find(function(name)
      return name:match('%.tofu$') ~= nil
    end, opts)
    if not tofu[1] then
      return 'terraformls'
    end
  end
  return 'tofu_ls'
end

return function(server)
  return function(bufnr, on_dir)
    local root = vim.fs.root(bufnr, { { '.terraform', '.git' } })
    if root and select_server(bufnr, root) == server then
      on_dir(root)
    end
  end
end
