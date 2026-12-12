vim.keymap.set("n", "<leader>d", function()
  require("agent_review").show_changes()
end, { desc = "Changed files" })
