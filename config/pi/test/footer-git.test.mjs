import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import test from "node:test";
import { formatGitStatus, readGitStatus } from "../extensions/lib/footer-git.mjs";

function git(cwd, ...args) {
	return execFileSync("git", ["-C", cwd, ...args], { encoding: "utf8" }).trim();
}

function repository() {
	const root = join(mkdtempSync(join(tmpdir(), "footer-git-")), "shop");
	execFileSync("git", ["init", "--quiet", "--initial-branch=main", root]);
	git(root, "config", "user.email", "test@example.com");
	git(root, "config", "user.name", "Test");
	git(root, "commit", "--quiet", "--allow-empty", "-m", "initial");
	return root;
}

test("a linked worktree without an upstream appears once", () => {
	const root = repository();
	const worktree = join(root, "..", "pricing-architecture");
	try {
		git(root, "worktree", "add", "--quiet", "-b", "pricing-architecture", worktree);

		assert.equal(formatGitStatus(readGitStatus(worktree)), "shop/pricing-architecture");
	} finally {
		rmSync(dirname(root), { recursive: true, force: true });
	}
});

test("a session whose worktree was removed shows the fallback checkout", () => {
	const root = repository();
	const worktree = join(root, "..", "sts-views");
	try {
		git(root, "worktree", "add", "--quiet", "-b", "sts-views", worktree);
		git(root, "worktree", "remove", "--force", worktree);

		assert.equal(formatGitStatus(readGitStatus(worktree, root)), "shop main");
	} finally {
		rmSync(dirname(root), { recursive: true, force: true });
	}
});
