-- manual → internals/neovim

local map = vim.keymap.set

map("n", "<C-h>", "<C-w>h", { desc = "Go to left window" })
map("n", "<C-j>", "<C-w>j", { desc = "Go to lower window" })
map("n", "<C-k>", "<C-w>k", { desc = "Go to upper window" })
map("n", "<C-l>", "<C-w>l", { desc = "Go to right window" })

map("n", "<C-Up>", "<cmd>resize +2<CR>", { desc = "Increase height" })
map("n", "<C-Down>", "<cmd>resize -2<CR>", { desc = "Decrease height" })
map("n", "<C-Left>", "<cmd>vertical resize -2<CR>", { desc = "Decrease width" })
map("n", "<C-Right>", "<cmd>vertical resize +2<CR>", { desc = "Increase width" })

map("n", "<leader>|", "<cmd>vsplit<CR>", { desc = "Split right" })
map("n", "<leader>-", "<cmd>split<CR>", { desc = "Split below" })

map("n", "<S-h>", "<cmd>bprevious<CR>", { desc = "Previous buffer" })
map("n", "<S-l>", "<cmd>bnext<CR>", { desc = "Next buffer" })
map("n", "<leader>bd", "<cmd>bdelete<CR>", { desc = "Delete buffer" })

map("n", "<A-j>", "<cmd>m .+1<CR>==", { desc = "Move line down" })
map("n", "<A-k>", "<cmd>m .-2<CR>==", { desc = "Move line up" })
map("v", "<A-j>", ":m '>+1<CR>gv=gv", { desc = "Move selection down" })
map("v", "<A-k>", ":m '<-2<CR>gv=gv", { desc = "Move selection up" })

map("n", "<C-d>", "<C-d>zz")
map("n", "<C-u>", "<C-u>zz")
map("n", "n", "nzzzv")
map("n", "N", "Nzzzv")

map("v", "<", "<gv")
map("v", ">", ">gv")

map("n", "<leader>w", "<cmd>write<CR>", { desc = "Save" })
map("n", "<leader>q", "<cmd>quit<CR>", { desc = "Quit" })

map("x", "<leader>p", [["_dP]], { desc = "Paste (keep register)" })

-- Esc lands in Insert, after closing a focused picker or float (in Normal where
-- the screen is not a plain file). F6 goes to Normal and opens the leader; again
-- closes it.
local modes = { "n", "i", "v", "x", "s", "o" }
local esc = vim.api.nvim_replace_termcodes("<Esc>", true, false, true)
-- Unlike Esc, this does not move the cursor one cell left.
local leave_insert = vim.api.nvim_replace_termcodes("<C-\\><C-n>", true, false, true)

local function to_normal()
  local mode = vim.api.nvim_get_mode().mode
  -- Queued, never "x": that leaves later typed keys unprocessed.
  if mode == "i" or mode == "ic" or mode == "ix" then
    -- Leaving Insert moves the cursor one cell left: put it back.
    local col = vim.api.nvim_win_get_cursor(0)[2]
    vim.api.nvim_feedkeys(leave_insert, "n", false)
    vim.defer_fn(function()
      local row = vim.api.nvim_win_get_cursor(0)[1]
      local line = vim.api.nvim_get_current_line()
      vim.api.nvim_win_set_cursor(0, { row, math.min(col, math.max(#line - 1, 0)) })
    end, 1)
  elseif mode ~= "n" then
    vim.api.nvim_feedkeys(esc, "n", false)
  end
end

-- Which-key swallows Esc while its popup is open. Watch for the close: Esc then
-- lands in Insert, F6 in Normal.
local last_key = nil
local leader_watch = nil

vim.on_key(function(key)
  last_key = key
end)

local function watch_leader()
  if leader_watch then
    return
  end
  local uv = vim.uv or vim.loop
  local timer = uv.new_timer()
  local seen = false
  local deadline = uv.now() + 5000
  leader_watch = timer
  timer:start(30, 30, vim.schedule_wrap(function()
    -- Ticks queue up while the editor is busy; those after the close stop here.
    if timer:is_closing() then
      return
    end
    local ok, wk = pcall(require, "which-key.state")
    local open = ok and wk.state ~= nil
    if open then
      seen = true
    end
    if (seen and not open) or (not seen and uv.now() > deadline) then
      timer:stop()
      timer:close()
      leader_watch = nil
      if seen and last_key == esc then
        require("config.insert").start()
      end
    end
  end))
end

map(modes, "<Esc>", function()
  local bt = vim.bo.buftype
  -- A prompt buffer or a nofile float is a modal: close it, then Insert.
  if bt == "prompt" or (bt == "nofile" and vim.api.nvim_win_get_config(0).relative ~= "") then
    -- A prompt buffer holds its query as an unsaved change.
    pcall(vim.cmd, "close!")
    vim.schedule(require("config.insert").start)
    return
  end
  require("config.insert").start()
end, { desc = "Insert mode" })

map(modes, "<F6>", function()
  to_normal()
  -- From a timer: keys fed while a mapping resolves never reach which-key.
  watch_leader()
  vim.defer_fn(function()
    vim.api.nvim_input(" ")
  end, 10)
end, { desc = "Leader mode" })
require("config.cockpit")
