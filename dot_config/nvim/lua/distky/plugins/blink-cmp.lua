-- Completion, as in the LazyVim starter (its extras/coding/blink.lua), plus
-- <C-j> and <C-k>, and <Tab> to accept.

-- A <script> element, or one still without its closing tag: an ERROR node then.
local function is_script(node, bufnr)
  if node:type() == "script_element" then
    return true
  end
  local tag = node:type() == "ERROR" and node:named_child(0)
  return tag
    and tag:type() == "start_tag"
    and vim.treesitter.get_node_text(tag:named_child(0), bufnr) == "script"
end

-- Between the tags of a Svelte <script>.
local function in_script(bufnr, root, row, col)
  local node = root:named_descendant_for_range(row, col, row, col)
  while node and not is_script(node, bufnr) do
    node = node:parent()
  end
  if not node then
    return false
  end
  local _, _, start_row, start_col = node:named_child(0):range()
  local close = node:named_child(node:named_child_count() - 1)
  if row < start_row or (row == start_row and col < start_col) then
    return false
  end
  if close:type() ~= "end_tag" then
    return true
  end
  local end_row, end_col = close:range()
  return row < end_row or (row == end_row and col <= end_col)
end

-- Whether an attribute name goes after `text`, what follows a tag's name: not
-- past its ">", in a {expression}, in a quoted value or right after a "=".
local function takes_attribute(text)
  local quote, depth = nil, 0
  for char in text:gmatch(".") do
    if quote then
      quote = char ~= quote and quote or nil
    elseif char == '"' or char == "'" or (char == "`" and depth > 0) then
      quote = char
    elseif char == "{" then
      depth = depth + 1
    elseif char == "}" then
      depth = depth - 1
    elseif depth == 0 and (char == ">" or char == "<") then
      return false
    end
  end
  return text:find("^%s") ~= nil and not quote and depth == 0 and not text:find("=%s*[^%s\"'{}]*$")
end

-- An unfinished tag is often an ERROR node of any shape, so take only the tag's
-- name from the tree and read on from there.
local function in_tag_attributes(bufnr, root, row, col)
  local lines = vim.api.nvim_buf_get_text(bufnr, 0, 0, row, col, {})
  for i = #lines, 1, -1 do
    local starts = {}
    for at in lines[i]:gmatch("()<%a") do
      table.insert(starts, 1, at)
    end
    for _, at in ipairs(starts) do
      -- `at` is the "<" counted from 1, so the name's column counted from 0
      local node = root:named_descendant_for_range(i - 1, at, i - 1, at)
      if node and node:type() == "tag_name" then
        return takes_attribute(table.concat(lines, "\n", i):sub(at):match("^<[^%s/>]*(.*)$"))
      end
    end
  end
  return false
end

-- Where the cursor is in a Svelte buffer: "script", "attribute" (where a tag
-- takes an attribute name) or nil. The outer tree only: parse() without a range
-- leaves the injected ones alone.
local function svelte_place(bufnr, cursor)
  if vim.bo[bufnr].filetype ~= "svelte" then
    return
  end
  local ok, parser = pcall(vim.treesitter.get_parser, bufnr, "svelte")
  if not ok or not parser then
    return
  end
  local root = parser:parse()[1]:root()
  local row, col = cursor[1] - 1, cursor[2]
  return in_script(bufnr, root, row, col) and "script"
    or in_tag_attributes(bufnr, root, row, col) and "attribute"
    or nil
end

-- What svelte gives props, attributes, events and directives. Functions and
-- keywords (its "bind:" and the like) only without `data`: with it they are
-- TypeScript's globals.
local kinds = vim.lsp.protocol.CompletionItemKind
local field_kinds = { [kinds.Field] = true, [kinds.Method] = true, [kinds.Property] = true }
field_kinds[kinds.Value], field_kinds[kinds.Event] = true, true

-- In a <script>: no Emmet, and no auto-imports of components, which before
-- resolving svelte marks only by the name its generated code gives them.
local function wanted(item, place)
  local svelte = item.client_name == "svelte"
  if place == "attribute" then
    local kind = item.kind
    return svelte
      and (not kind or field_kinds[kind] or (not item.data and (kind == kinds.Function or kind == kinds.Keyword)))
      or false
  end
  local data = svelte and item.data
  return item.client_name ~= "emmet_ls"
    and not (data and data.source and data.name and vim.endswith(data.name, "__SvelteComponent_"))
end

return {
  "saghen/blink.cmp",
  version = "1.*", -- a release, so the prebuilt fuzzy matcher can be downloaded
  event = { "InsertEnter", "CmdlineEnter" }, -- earlier with nvim-lspconfig, which needs its capabilities
  dependencies = {
    "rafamadriz/friendly-snippets", -- useful snippets
  },
  opts = {
    -- snacks' bigfile turns completion off with b:completion; paths, and the words
    -- of a file within the buffer source's size limit, still help there, and
    -- "force" is how blink is told to ignore it
    enabled = function()
      return vim.bo.filetype == "bigfile" and "force" or true
    end,
    keymap = {
      preset = "enter",
      ["<C-y>"] = { "select_and_accept" },
      ["<Tab>"] = { "select_and_accept", "snippet_forward", "fallback" },
      ["<C-k>"] = { "select_prev", "fallback" }, -- previous suggestion
      ["<C-j>"] = { "select_next", "fallback" }, -- next suggestion
    },
    appearance = {
      -- LazyVim's icons.kinds
      kind_icons = {
        Class = " ",
        Color = " ",
        Constant = "󰏿 ",
        Constructor = " ",
        Enum = " ",
        EnumMember = " ",
        Event = " ",
        Field = " ",
        File = " ",
        Folder = " ",
        Function = "󰊕 ",
        Interface = " ",
        Keyword = " ",
        Method = "󰊕 ",
        Module = " ",
        Operator = " ",
        Property = " ",
        Reference = " ",
        Snippet = "󱄽 ",
        Struct = "󰆼 ",
        Text = " ",
        TypeParameter = " ",
        Unit = " ",
        Value = " ",
        Variable = "󰀫 ",
      },
    },
    completion = {
      -- with no word typed yet, as after a "{", nothing is selected, so <CR> makes a new line
      list = {
        selection = {
          preselect = function(ctx)
            return ctx.get_keyword() ~= ""
          end,
        },
      },
      trigger = {
        -- svelte answers a request triggered by "$" with nothing, and blink keeps
        -- that answer, so runes would never show: ask at the next letter instead
        -- (blink.cmp issue #1770)
        show_on_blocked_trigger_characters = function()
          local blocked = { " ", "\n", "\t" }
          if vim.bo.filetype == "svelte" then
            table.insert(blocked, "$")
          end
          return blocked
        end,
      },
      accept = { auto_brackets = { enabled = true } },
      menu = { draw = { treesitter = { "lsp" } } },
      documentation = { auto_show = true, auto_show_delay_ms = 200 },
      ghost_text = { enabled = true },
    },
    sources = {
      default = { "lsp", "path", "snippets", "buffer" },
      per_filetype = {
        lua = { inherit_defaults = true, "lazydev" },
        -- Only the server where a tag takes an attribute. Without "buffer" in the
        -- list, "lsp" does not fall back to it either.
        svelte = function()
          local place = svelte_place(vim.api.nvim_get_current_buf(), vim.api.nvim_win_get_cursor(0))
          return place == "attribute" and { "lsp" } or { inherit_defaults = true }
        end,
      },
      providers = {
        lsp = {
          transform_items = function(context, items)
            local place = svelte_place(context.bufnr, context.cursor)
            if not place then
              return items
            end
            return vim.tbl_filter(function(item)
              return wanted(item, place)
            end, items)
          end,
        },
        -- above lua_ls, which also completes module names
        lazydev = { name = "LazyDev", module = "lazydev.integrations.blink", score_offset = 100 },
      },
    },
    cmdline = {
      enabled = true,
      keymap = { preset = "cmdline", ["<Right>"] = false, ["<Left>"] = false },
      completion = {
        list = { selection = { preselect = false } },
        menu = {
          auto_show = function()
            return vim.fn.getcmdtype() == ":"
          end,
        },
        ghost_text = { enabled = true },
      },
    },
  },
}
