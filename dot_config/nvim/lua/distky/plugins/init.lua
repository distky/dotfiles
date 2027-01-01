return {
  { "nvim-lua/plenary.nvim", lazy = true }, -- lua functions that many plugins use
  { "nvim-tree/nvim-web-devicons", lazy = true }, -- file icons, in colors of their own; loads when asked for
  {
    "christoomey/vim-tmux-navigator", -- tmux & split window navigation
    event = "VeryLazy",
    config = function()
      require("distky.ui.terminal").map_navigation() -- after the plugin's own
    end,
  },
}
