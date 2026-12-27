export function mainCheckoutFor(cwd, home) {
	const worktrees = `${home}/Code/worktrees/`;
	if (!cwd.startsWith(worktrees)) return;

	const [repository, worktree] = cwd.slice(worktrees.length).split("/");
	return worktree ? `${home}/Code/${repository}` : undefined;
}
