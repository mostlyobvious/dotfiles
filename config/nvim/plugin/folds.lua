local treesitter_foldexpr = "v:lua.vim.treesitter.foldexpr()"
local lsp_foldexpr = "v:lua.vim.lsp.foldexpr()"

vim.o.foldmethod = "expr"
vim.o.foldexpr = treesitter_foldexpr
vim.o.foldlevel = 99
vim.o.foldlevelstart = 99

local function set_fold_provider(bufnr)
  local has_lsp_folds = #vim.lsp.get_clients({
    bufnr = bufnr,
    method = "textDocument/foldingRange",
  }) > 0

  for _, winid in ipairs(vim.fn.win_findbuf(bufnr)) do
    if has_lsp_folds then
      vim.wo[winid].foldexpr = lsp_foldexpr
      vim.wo[winid].foldtext = "v:lua.vim.lsp.foldtext()"
    else
      vim.wo[winid].foldexpr = treesitter_foldexpr
      vim.wo[winid].foldtext = "foldtext()"
    end
  end
end

vim.api.nvim_create_autocmd({ "BufWinEnter", "LspAttach" }, {
  callback = function(ev)
    set_fold_provider(ev.buf)
  end,
})

vim.api.nvim_create_autocmd("LspDetach", {
  callback = function(ev)
    vim.schedule(function()
      if vim.api.nvim_buf_is_valid(ev.buf) then
        set_fold_provider(ev.buf)
      end
    end)
  end,
})

vim.keymap.set("n", "<leader>f", "za", { desc = "Toggle fold" })
vim.keymap.set("n", "<leader>F", "zi", { desc = "Toggle all folds" })
