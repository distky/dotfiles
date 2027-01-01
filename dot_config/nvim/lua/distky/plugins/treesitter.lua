-- nvim-treesitter (main branch) only installs parsers and supplies queries.
-- Highlighting and indent are switched on natively per filetype below.
-- Incremental selection is Neovim's built-in `an` / `in` (visual mode).
-- Parsers for filetypes with no language pack; each pack in
-- lua/distky/languages/ adds its own.
local parsers = {
  "json",
  "yaml",
  "prisma",
  "markdown",
  "markdown_inline",
  "graphql",
  "bash",
  "vim",
  "gitignore",
  "query",
  "vimdoc",
  "c",
}

return {
  {
    "nvim-treesitter/nvim-treesitter",
    branch = "main",
    -- Its README rules out lazy loading, but all that matters is that the autocommand
    -- below exists before the first file gets its filetype.
    event = { "BufReadPre", "BufNewFile", "StdinReadPre", "VeryLazy" },
    cmd = { "TSInstall", "TSUpdate", "TSUninstall", "TSLog" },
    build = ":TSUpdate",
    config = function()
      local ts = require("nvim-treesitter")
      ts.install(vim.list_extend(parsers, require("distky.languages").parsers))

      vim.api.nvim_create_autocmd("FileType", {
        group = vim.api.nvim_create_augroup("distky_treesitter", { clear = true }),
        callback = function(ev)
          local lang = vim.treesitter.language.get_lang(ev.match)
          if not lang or not vim.treesitter.language.add(lang) then
            return
          end
          vim.treesitter.start(ev.buf, lang)
          if vim.treesitter.query.get(lang, "indents") then
            vim.bo[ev.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
          end
        end,
      })
    end,
  },
  {
    "windwp/nvim-ts-autotag",
    event = { "BufReadPre", "BufNewFile" },
    opts = {},
  },
}
