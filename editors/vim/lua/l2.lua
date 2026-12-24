-- Neovim: the language server and the tree-sitter highlighting of an L2
-- buffer (plugin/l2.vim calls attach for each).
local M = {}

function M.attach()
  local buf = vim.api.nvim_get_current_buf()
  if vim.g.l2_treesitter ~= 0 then
    -- (fails, and leaves syntax/l2.vim's, when there is no parser)
    pcall(vim.treesitter.start, buf, 'l2')
  end
  if vim.g.l2_lsp == 0 or vim.bo[buf].buftype ~= '' or vim.fn.executable(vim.g.l2_command) == 0 then
    return
  end
  local name = vim.api.nvim_buf_get_name(buf)
  local dir = name ~= '' and vim.fs.dirname(name) or vim.fn.getcwd()
  local marker = vim.fs.find({ 'project.sl', '.git' }, { upward = true, path = dir })[1]
  vim.lsp.start({
    name = 'l2',
    cmd = { vim.g.l2_command, 'lsp' },
    root_dir = marker and vim.fs.dirname(marker) or dir,
  })
end

return M
