-- manual → internals/neovim

return {
  {
    "coder/claudecode.nvim",
    cmd = {
      "ClaudeCode", "ClaudeCodeFocus", "ClaudeCodeSelectModel", "ClaudeCodeAdd",
      "ClaudeCodeSend", "ClaudeCodeTreeAdd", "ClaudeCodeStatus", "ClaudeCodeStart",
      "ClaudeCodeStop", "ClaudeCodeOpen", "ClaudeCodeClose", "ClaudeCodeDiffAccept",
      "ClaudeCodeDiffDeny", "ClaudeCodeCloseAllDiffs",
    },
    keys = {
      { "<leader>x", nil, desc = "Claude" },
      { "<leader>xc", "<cmd>ClaudeCode<cr>", desc = "Toggle Claude" },
      { "<leader>xf", "<cmd>ClaudeCodeFocus<cr>", desc = "Focus Claude" },
      { "<leader>xr", "<cmd>ClaudeCode --resume<cr>", desc = "Resume Claude" },
      { "<leader>xC", "<cmd>ClaudeCode --continue<cr>", desc = "Continue Claude" },
      { "<leader>xm", "<cmd>ClaudeCodeSelectModel<cr>", desc = "Select Claude model" },
      { "<leader>xb", "<cmd>ClaudeCodeAdd %<cr>", desc = "Add current buffer" },
      { "<leader>xs", "<cmd>ClaudeCodeSend<cr>", mode = "v", desc = "Send to Claude" },
      { "<leader>xs", "<cmd>ClaudeCodeTreeAdd<cr>", desc = "Add file", ft = { "oil", "snacks_picker_list" } },
      { "<leader>xa", "<cmd>ClaudeCodeDiffAccept<cr>", desc = "Accept diff" },
      { "<leader>xd", "<cmd>ClaudeCodeDiffDeny<cr>", desc = "Deny diff" },
    },
    opts = {
      terminal_cmd = "kern launch claude",
      terminal = { split_width_percentage = 0.30 },
      diff_opts = { layout = "vertical" },
    },
    dependencies = { "folke/snacks.nvim", "mr55p-dev/claude-tmux.nvim" },
    config = function(_, opts)
      local ok_provider, claude_tmux = pcall(require, "claude-tmux")
      if ok_provider and claude_tmux.is_available() then
        opts.terminal = opts.terminal or {}
        -- No split_side: claudecode merges its own defaults over this table, so it always
        -- ends at `right` (measured). Keys it does not define survive.
        opts.terminal.provider = claude_tmux.setup({
          toggle_key = "<C-j>", -- nvim's window-down is untouched: lands in tmux, pane-local
          split_size = 30,
        })
      end

      require("claudecode").setup(opts)
    end,
  },
}
