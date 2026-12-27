import { execFileSync } from "node:child_process";
import { basename } from "node:path";

function git(cwd, ...args) {
	return execFileSync("git", ["-C", cwd, "--no-optional-locks", ...args], {
		encoding: "utf8",
		stdio: ["ignore", "pipe", "ignore"],
	}).trim();
}

function inspectGitStatus(cwd) {
	const output = git(cwd, "rev-parse", "--path-format=absolute", "--git-common-dir", "--git-dir", "--show-toplevel");
	const [commonDir = "", gitDir = "", topLevel = ""] = output.split("\n");
	const repository = basename(commonDir.replace(/\/\.git$/, ""));
	const worktree = gitDir !== commonDir ? basename(topLevel) : "";
	const location = worktree && worktree !== repository ? `${repository}/${worktree}` : repository;
	const branch = git(cwd, "branch", "--show-current");
	try {
		const counts = git(cwd, "rev-list", "--count", "--left-right", "@{upstream}...@");
		const [behind = "0", ahead = "0"] = counts.split("\t");
		return { location, branch, ahead: Number(ahead), behind: Number(behind) };
	} catch {
		return { location, branch, ahead: 0, behind: 0 };
	}
}

export function readGitStatus(cwd, fallbackCwd = process.cwd()) {
	try {
		return inspectGitStatus(cwd);
	} catch {
		if (fallbackCwd !== cwd) {
			try {
				return inspectGitStatus(fallbackCwd);
			} catch {}
		}
		return { location: basename(fallbackCwd), branch: "", ahead: 0, behind: 0 };
	}
}

export function formatGitStatus({ location, branch, ahead, behind }) {
	const locationName = location.split("/").at(-1);
	const distinctBranch = branch && branch !== locationName ? branch : "";
	const arrows = [ahead > 0 ? `↑${ahead}` : "", behind > 0 ? `↓${behind}` : ""].filter(Boolean).join(" ");
	return [location, distinctBranch, arrows].filter(Boolean).join(" ");
}
