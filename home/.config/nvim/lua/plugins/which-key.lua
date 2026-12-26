-- manual → internals/neovim

return {
  "folke/which-key.nvim",
  event = "VeryLazy",
  opts = {
    delay = 0,
    spec = {
      { "<leader>f", group = "find" },
      { "<leader>b", group = "buffer" },
      { "<leader>c", group = "code" },
      { "<leader>r", group = "rename/refactor" },
      { "<leader>t", group = "table" },
      { "<leader>s", group = "session" },
      -- In the spec, not a later add(): an unknown key is fed back with its prefix,
      -- which re-opens the popup.
      {
        "<leader><F6>",
        function()
          require("which-key.state").stop()
        end,
        desc = "Close the leader, stay in Normal",
        hidden = true,
      },
      {
        "<leader><Esc>",
        function()
          require("which-key.state").stop()
          require("config.insert").start()
        end,
        desc = "Close the leader and return to Insert",
        hidden = true,
      },
    },
  },
}
