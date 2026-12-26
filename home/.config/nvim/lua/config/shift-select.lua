-- manual → internals/neovim

vim.o.keymodel = "startsel,stopsel"

vim.keymap.set("v", "<C-c>", "y", { desc = "Copy to clipboard" })
vim.keymap.set("v", "<C-v>", [["_dP]], { desc = "Paste over selection" })
