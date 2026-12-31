local M = {}

local labels = {
  working = "agent working",
  idle = "agent idle",
  waiting = "agent waiting for you",
}

local started = false
local pending = false
local quickfix
local targets = {}
local LOOKUP_RETRY_MS = 60000

local function run(command, on_success, on_failure)
  vim.system(
    command,
    {},
    vim.schedule_wrap(function(result)
      if result.code == 0 then
        on_success(result.stdout)
      elseif on_failure then
        on_failure()
      end
    end)
  )
end

local function git(arguments, on_lines, on_failure)
  run({ "git", unpack(arguments) }, function(stdout)
    on_lines(vim.split(stdout, "\n", { trimempty = true }))
  end, on_failure)
end

local function look_up_target(on_target)
  local function missing()
    on_target(nil)
  end
  git({ "remote", "get-url", "origin" }, function(urls)
    if (urls[1] or ""):find("github.com", 1, true) then
      run({ "gh", "pr", "view", "--json", "baseRefName" }, function(stdout)
        on_target(vim.json.decode(stdout).baseRefName)
      end, missing)
    else
      run({ "glab", "mr", "view", "-F", "json" }, function(stdout)
        on_target(vim.json.decode(stdout).target_branch)
      end, missing)
    end
  end, missing)
end

-- A found target is kept for the session; a branch without an MR is asked again
-- after a minute, so an MR opened later still narrows the base.
local function with_base(on_base)
  local function merge_base(target)
    git({ "merge-base", target and ("origin/" .. target) or "origin/HEAD", "HEAD" }, function(revisions)
      on_base(revisions[1])
    end, target and function()
      merge_base(nil)
    end)
  end

  git({ "branch", "--show-current" }, function(lines)
    local branch = lines[1]
    local known = branch and targets[branch]
    if not branch or (known and (known.target or vim.uv.now() - known.at < LOOKUP_RETRY_MS)) then
      return merge_base(known and known.target)
    end
    look_up_target(function(target)
      targets[branch] = { target = target, at = vim.uv.now() }
      merge_base(target)
    end)
  end)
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

local function git_paths(command, arguments, on_paths)
  run({ "git", command, "-z", unpack(arguments) }, function(stdout)
    on_paths(vim.split(stdout, "\0", { plain = true, trimempty = true }))
  end)
end

local function list_changes_since(base, on_listed)
  git_paths("diff", { "--name-only", base }, function(tracked)
    git_paths("ls-files", { "--others", "--exclude-standard" }, function(untracked)
      list_changes(vim.list_extend(tracked, untracked))
      if on_listed then
        on_listed()
      end
    end)
  end)
end

local function refresh()
  pending = false
  vim.cmd.checktime()

  with_base(function(base)
    require("gitsigns").change_base(base, true)
    list_changes_since(base)
  end)
end

function M.show_changes()
  with_base(function(base)
    list_changes_since(base, function()
      vim.cmd.copen()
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
