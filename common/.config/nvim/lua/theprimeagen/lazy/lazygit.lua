return {
	"kdheepak/lazygit.nvim",
	cmd = "LazyGit",
	keys = {
		{ "<leader>gg", "<cmd>LazyGit<cr>", desc = "LazyGit" },
	},
	dependencies = {
		"nvim-lua/plenary.nvim",
	},
	init = function()
		require("theprimeagen.backdrop").attach("lazygit")
	end,
}
