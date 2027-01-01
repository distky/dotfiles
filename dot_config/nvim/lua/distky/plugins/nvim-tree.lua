return {
  "nvim-tree/nvim-tree.lua",
  cmd = { "NvimTreeToggle", "NvimTreeFindFileToggle", "NvimTreeCollapse", "NvimTreeRefresh", "NvimTreeOpen", "NvimTreeFocus", "NvimTreeFindFile" },
  keys = {
    { "<leader>ee", "<cmd>NvimTreeToggle<CR>", desc = "Toggle file explorer" },
    { "<leader>ef", "<cmd>NvimTreeFindFileToggle<CR>", desc = "Toggle file explorer on current file" },
    { "<leader>ec", "<cmd>NvimTreeCollapse<CR>", desc = "Collapse file explorer" },
    { "<leader>er", "<cmd>NvimTreeRefresh<CR>", desc = "Refresh file explorer" },
  },
  init = function()
    -- recommended settings from nvim-tree documentation
    vim.g.loaded_netrw = 1
    vim.g.loaded_netrwPlugin = 1

    -- It also shows folders that are opened, as in `nvim .`, so load it for the first one
    vim.api.nvim_create_autocmd("BufEnter", {
      group = vim.api.nvim_create_augroup("distky_tree_folder", { clear = true }),
      nested = true,
      callback = function(ev)
        if package.loaded["nvim-tree"] then
          return true -- it has its own autocommand now
        elseif vim.fn.isdirectory(vim.api.nvim_buf_get_name(ev.buf)) == 1 then
          require("nvim-tree")
          vim.api.nvim_exec_autocmds("BufEnter", { group = "NvimTree", buffer = ev.buf })
          return true
        end
      end,
    })
  end,
  config = function()
    local nvimtree = require("nvim-tree")

    nvimtree.setup({
      view = {
        width = 35,
        relativenumber = true,
      },
      -- change folder arrow icons
      renderer = {
        -- show folders that only hold one folder as a single row (Java packages)
        group_empty = true,
        indent_markers = {
          enable = true,
        },
        icons = {
          glyphs = {
            folder = {
              arrow_closed = "", -- arrow when folder is closed
              arrow_open = "", -- arrow when folder is open
            },
          },
        },
      },
      -- keep the open file selected in the tree
      update_focused_file = {
        enable = true,
      },
      -- disable window_picker for
      -- explorer to work well with
      -- window splits
      actions = {
        open_file = {
          window_picker = {
            enable = false,
          },
        },
      },
      filters = {
        custom = { ".DS_Store" },
      },
      git = {
        ignore = false,
      },
    })
  end,
}
