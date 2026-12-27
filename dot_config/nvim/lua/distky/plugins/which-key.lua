return {
  "folke/which-key.nvim",
  event = "VeryLazy",
  init = function()
    vim.o.timeout = true
    vim.o.timeoutlen = 500
  end,
  opts = {
    spec = { { "<leader>z", group = "notes" }, { "<leader>u", group = "ui / toggles" }, { "<leader>w", group = "sessions" } },
  },
}
