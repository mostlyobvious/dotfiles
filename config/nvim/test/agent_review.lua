local review = dofile("config/nvim/lua/agent_review.lua")
local repo = vim.fn.tempname()
vim.fn.mkdir(repo)
vim.fn.chdir(repo)

local function git(...)
  local result = vim.system({ "git", ... }):wait()
  assert(result.code == 0, result.stderr)
end

git("init", "-q")
git("-c", "user.name=Review", "-c", "user.email=review@example.invalid", "commit", "--allow-empty", "-qm", "Base")
git("update-ref", "refs/remotes/origin/HEAD", "HEAD")
vim.fn.writefile({}, "tracked\tnotes.md")
git("add", "tracked\tnotes.md")
vim.fn.writefile({}, "new\r\nnotes.md")

review.show_changes()
assert(vim.wait(2000, function() return #vim.fn.getqflist() > 0 end))
local files = vim.tbl_map(function(item) return vim.fn.bufname(item.bufnr) end, vim.fn.getqflist())
assert(vim.deep_equal(files, { "tracked\tnotes.md", "new\r\nnotes.md" }), vim.inspect(files))
