-- picker over the modified buffers
local function unsaved_buffers()
  local bufs = vim.tbl_filter(function(b)
    local buftype = vim.bo[b.bufnr].buftype
    return buftype == "" or buftype == "acwrite"
  end, vim.fn.getbufinfo({ bufmodified = 1 }))

  if #bufs == 0 then
    vim.notify("No unsaved buffers")
    return
  end

  local conf = require("telescope.config").values

  require("telescope.pickers")
    .new({}, {
      prompt_title = "Unsaved Buffers",
      finder = require("telescope.finders").new_table({
        results = bufs,
        entry_maker = function(b)
          local name = b.name ~= "" and vim.fn.fnamemodify(b.name, ":~:.") or "[No Name]"
          return {
            value = b,
            display = name,
            ordinal = name,
            bufnr = b.bufnr,
            filename = b.name ~= "" and b.name or name,
            lnum = math.max(b.lnum, 1),
          }
        end,
      }),
      sorter = conf.generic_sorter({}),
      previewer = conf.grep_previewer({}),
    })
    :find()
end

return {
  "nvim-telescope/telescope.nvim",
  version = "*", -- latest release; 0.1.x calls nvim-treesitter's removed master-branch modules
  -- loaded on first use: these keys, :Telescope, or a require() from another module
  cmd = "Telescope",
  keys = {
    { "<leader>ff", "<cmd>Telescope find_files<cr>", desc = "Fuzzy find files in cwd" },
    { "<leader>fr", "<cmd>Telescope oldfiles<cr>", desc = "Fuzzy find recent files" },
    { "<leader>fs", "<cmd>Telescope live_grep<cr>", desc = "Find string in cwd" },
    { "<leader>fc", "<cmd>Telescope grep_string<cr>", desc = "Find string under cursor in cwd" },
    { "<leader>ft", "<cmd>TodoTelescope<cr>", desc = "Find todos" },
    { "<leader>fm", unsaved_buffers, desc = "Find modified (unsaved) buffers" },
  },
  dependencies = {
    "nvim-lua/plenary.nvim",
    { "nvim-telescope/telescope-fzf-native.nvim", build = "make" },
    "nvim-tree/nvim-web-devicons",
    "folke/todo-comments.nvim",
  },
  config = function()
    local telescope = require("telescope")
    local actions = require("telescope.actions")

    telescope.setup({
      defaults = {
        path_display = { "smart" },
        mappings = {
          i = {
            ["<C-k>"] = actions.move_selection_previous, -- move to prev result
            ["<C-j>"] = actions.move_selection_next, -- move to next result
            ["<C-q>"] = actions.send_selected_to_qflist + actions.open_qflist,
          },
        },
      },
    })

    telescope.load_extension("fzf")
  end,
}
