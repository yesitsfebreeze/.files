-- manual → internals/neovim
-- Only a plain editable file gets Insert; every other screen stays in Normal.
local M = {}

function M.editable(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(buf) then
    return false
  end
  if vim.bo[buf].buftype ~= "" or not vim.bo[buf].modifiable or vim.bo[buf].readonly then
    return false
  end
  -- Plugin buffers are named like oil://.
  return not vim.api.nvim_buf_get_name(buf):match("^%a[%w+.-]*://")
end

function M.start()
  if M.editable() then
    vim.cmd("startinsert")
  elseif vim.api.nvim_get_mode().mode ~= "n" then
    vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "n", false)
  end
end

return M
