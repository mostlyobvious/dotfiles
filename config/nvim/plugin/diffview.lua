require("lazyload").on_vim_enter(function()
  vim.pack.add({
    "https://github.com/sindrets/diffview.nvim",
  })

  vim.keymap.set("n", "<leader>d", "<Cmd>DiffviewOpen<CR>", { desc = "Open diff view" })
  vim.keymap.set("n", "<leader>D", "<Cmd>DiffviewClose<CR>", { desc = "Close diff view" })
end)
