return {
	"folke/flash.nvim",
	event = "VeryLazy",
	---@type Flash.Config
	opts = {
		modes = {
			search = {
				enabled = true,
			},
			-- char = {
			--   jump_labels = true,
			-- },
		},
	},
	config = function(_, opts)
		require("flash").setup(opts)
		-- flash lists the outer language's nodes before an injected one's, so in a Svelte
		-- script it selected the whole script first. Innermost first, as in a plain file.
		local treesitter = require("flash.plugins.treesitter")
		local get_nodes = treesitter.get_nodes
		treesitter.get_nodes = function(win, pos)
			pos = pos or require("flash.search.pos")()
			local all = get_nodes(win, pos)
			local at = { pos[1] - 1, pos[2], pos[1] - 1, pos[2] }
			-- Other injections (`{expressions}` in the markup) offer their root from anywhere
			local nodes = vim.tbl_filter(function(match)
				return vim.treesitter.node_contains(match.node, at)
			end, all)
			nodes = #nodes > 0 and nodes or all
			table.sort(nodes, function(a, b)
				if a.pos ~= b.pos then
					return a.pos > b.pos
				end
				return a.end_pos < b.end_pos
			end)
			for i, match in ipairs(nodes) do
				match.first = i == 1
				match.depth = #nodes - i
			end
			return nodes
		end
	end,
  -- stylua: ignore
  keys = {
    { "s", mode = { "n", "x", "o" }, function() require("flash").jump() end, desc = "Flash" },
    -- Not in visual mode: there `S` is nvim-surround's
    { "S", mode = { "n", "o" }, function() require("flash").treesitter() end, desc = "Flash Treesitter" },
    { "r", mode = "o", function() require("flash").remote() end, desc = "Remote Flash" },
    { "R", mode = { "o", "x" }, function() require("flash").treesitter_search() end, desc = "Treesitter Search" },
    { "<c-s>", mode = { "c" }, function() require("flash").toggle() end, desc = "Toggle Flash Search" },
  },
}
