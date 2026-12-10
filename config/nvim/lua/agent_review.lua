local M = {}

local labels = {
  working = "agent working",
  idle = "agent idle",
  waiting = "agent waiting for you",
}

local started = false
local pending = false
local quickfix

local function git(arguments, on_lines)
  vim.system(
    { "git", unpack(arguments) },
    { text = true },
    vim.schedule_wrap(function(result)
      if result.code == 0 then
        on_lines(vim.split(result.stdout, "\n", { trimempty = true }))
      end
    end)
  )
end

local function list_changes(files)
  local items = {}
  for _, file in ipairs(files) do
    table.insert(items, { filename = file, lnum = 1, text = "changed" })
  end

  local list = { title = "Agent changes", items = items }
  if quickfix and vim.fn.getqflist({ id = quickfix }).id == quickfix then
    list.id = quickfix
    vim.fn.setqflist({}, "r", list)
  else
    -- A new list becomes the current one, so it is created only once.
    vim.fn.setqflist({}, " ", list)
    quickfix = vim.fn.getqflist({ id = 0 }).id
  end
end

local function refresh()
  pending = false
  vim.cmd.checktime()

  git({ "merge-base", "origin/HEAD", "HEAD" }, function(revisions)
    local base = revisions[1]
    vim.g.agent_review_base = base
    require("gitsigns").change_base(base, true)
    if require("diffview.lib").get_current_view() then
      vim.cmd("DiffviewRefresh")
    end

    git({ "diff", "--name-only", base }, function(tracked)
      git({ "ls-files", "--others", "--exclude-standard" }, function(untracked)
        list_changes(vim.list_extend(tracked, untracked))
      end)
    end)
  end)
end

local function start()
  started = true
  vim.o.statusline = vim.o.statusline .. " %{get(g:, 'agent_review_status', '')}"

  vim.api.nvim_create_autocmd("FileChangedShell", {
    group = vim.api.nvim_create_augroup("agent_review", {}),
    callback = function(event)
      if vim.v.fcs_reason == "deleted" then
        return
      end
      if vim.bo[event.buf].modified then
        vim.v.fcs_choice = ""
        vim.notify(event.file .. " changed on disk; the buffer keeps your unsaved edits", vim.log.levels.WARN)
      else
        vim.v.fcs_choice = "reload"
      end
    end,
  })
end

function M.update(status)
  if not started then
    start()
  end
  vim.g.agent_review_status = labels[status] or ""
  vim.cmd("redrawstatus!")

  if not pending then
    pending = true
    require("lazyload").on_vim_enter(function()
      vim.defer_fn(refresh, 100)
    end)
  end
  return ""
end

return M
