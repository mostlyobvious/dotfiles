require("lazyload").on_vim_enter(function()
  vim.pack.add({
    "https://github.com/sindrets/diffview.nvim",
  })
  require("diffview").setup({ use_icons = false })

  vim.keymap.set("n", "<leader>d", function()
    vim.cmd.DiffviewOpen(vim.g.agent_review_base)
  end, { desc = "Open diff view" })
  vim.keymap.set("n", "<leader>D", "<Cmd>DiffviewClose<CR>", { desc = "Close diff view" })
end)
