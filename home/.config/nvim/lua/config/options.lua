-- manual → internals/neovim

local opt = vim.opt

vim.g.mapleader = " "
vim.g.maplocalleader = " "

opt.number = true
opt.relativenumber = true
opt.cursorline = true
opt.signcolumn = "yes"
opt.scrolloff = 999
opt.sidescrolloff = 8
opt.wrap = false
opt.showmode = false
opt.shortmess:append("I") -- no intro screen on an empty start
opt.splitright = true
opt.splitbelow = true
opt.pumheight = 10

opt.expandtab = true
opt.shiftwidth = 2
opt.tabstop = 2
opt.softtabstop = 2
opt.smartindent = true
opt.breakindent = true

opt.ignorecase = true
opt.smartcase = true
opt.hlsearch = false

opt.swapfile = false
opt.undofile = true
opt.updatetime = 250
opt.timeoutlen = 400

opt.clipboard = "unnamedplus"
opt.virtualedit = "block"
opt.fillchars = { eob = " " }
opt.list = true
opt.listchars = { eol = "↵", tab = "→ ", multispace = "·", trail = "·", nbsp = "␣" }

opt.laststatus = 3

-- OFF is not enough: nvim 0.12 writes a START line per launch whatever the level.
-- Cap the file before `vim.lsp` loads.
local lsp_log = vim.fs.joinpath(vim.fn.stdpath("log"), "lsp.log")
if (vim.uv.fs_stat(lsp_log) or { size = 0 }).size > 1e6 then os.remove(lsp_log) end
vim.lsp.log.set_level(vim.log.levels.OFF)
