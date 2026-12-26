-- manual → internals/neovim

require("config.options")

vim.filetype.add({
  extension = {
    jd = "markdown",
  },
})

-- A stable second socket: v:servername is random, so nothing outside could address
-- this instance. `nvim --server <sock> --remote-expr` drives it and reads its LSP.
local run = vim.fn.fnamemodify(vim.fn.stdpath("run"), ":h")
vim.g.agent_socket = ("%s/agent-%d.sock"):format(run, vim.fn.getpid())
pcall(vim.fn.serverstart, vim.g.agent_socket)

require("config.keymaps")

require("config.shift-select")

require("config.autocmds")

require("config.lazy")
