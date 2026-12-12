import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { truncateToWidth } from "@earendil-works/pi-tui";
import { execFileSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, join } from "node:path";

type CodexRateWindow = {
	reset_at?: number;
	limit_window_seconds?: number;
	used_percent?: number;
	window_minutes?: number;
};

type CodexRateLimit = {
	primary_window?: CodexRateWindow;
	secondary_window?: CodexRateWindow;
};

type CodexUsageResponse = {
	rate_limit?: CodexRateLimit;
};

type CodexCredentials = {
	accessToken: string;
	accountId?: string;
};

type Quota = {
	usedPercent: number;
	resetAt?: number;
};

type GitStatus = {
	location: string;
	ahead: number;
	behind: number;
};

function loadCodexCredentials(): CodexCredentials | undefined {
	const authPath = join(homedir(), ".pi", "agent", "auth.json");
	if (!existsSync(authPath)) return undefined;

	try {
		const data = JSON.parse(readFileSync(authPath, "utf8")) as {
			"openai-codex"?: { access?: string; accountId?: string };
		};
		const codexAuth = data["openai-codex"];
		if (!codexAuth?.access) return undefined;
		return { accessToken: codexAuth.access, accountId: codexAuth.accountId };
	} catch {
		return undefined;
	}
}

function windowSeconds(window: CodexRateWindow): number | undefined {
	if (typeof window.limit_window_seconds === "number") return window.limit_window_seconds;
	if (typeof window.window_minutes === "number") return window.window_minutes * 60;
	return undefined;
}

function windowRole(window: CodexRateWindow): "session" | "weekly" | "unknown" {
	const seconds = windowSeconds(window);
	if (!seconds) return "session";
	const hours = Math.round(seconds / 3600);
	if (hours === 5) return "session";
	if (hours === 168) return "weekly";
	return "unknown";
}

function sessionWindow(rateLimit: CodexRateLimit | undefined): CodexRateWindow | undefined {
	const primary = rateLimit?.primary_window;
	const secondary = rateLimit?.secondary_window;
	if (primary && windowRole(primary) === "session") return primary;
	if (secondary && windowRole(secondary) === "session") return secondary;
	if (primary && windowRole(primary) !== "weekly") return primary;
	if (secondary && windowRole(secondary) !== "weekly") return secondary;
	return undefined;
}

function quotaFromWindow(window: CodexRateWindow | undefined): Quota | undefined {
	if (typeof window?.used_percent !== "number" || !Number.isFinite(window.used_percent)) return undefined;
	return {
		usedPercent: Math.max(0, Math.min(100, window.used_percent)),
		resetAt: typeof window.reset_at === "number" ? window.reset_at : undefined,
	};
}

function codexWindowFromHeaders(headers: Record<string, string>, prefix: "primary" | "secondary"): CodexRateWindow | undefined {
	const normalized = new Map(Object.entries(headers).map(([key, value]) => [key.toLowerCase(), value]));
	const used = Number(normalized.get(`x-codex-${prefix}-used-percent`));
	if (!Number.isFinite(used)) return undefined;

	const minutes = Number(normalized.get(`x-codex-${prefix}-window-minutes`));
	return {
		used_percent: used,
		window_minutes: Number.isFinite(minutes) ? minutes : undefined,
	};
}

function quotaFromHeaders(headers: Record<string, string>): Quota | undefined {
	return quotaFromWindow(
		sessionWindow({
			primary_window: codexWindowFromHeaders(headers, "primary"),
			secondary_window: codexWindowFromHeaders(headers, "secondary"),
		}),
	);
}

async function fetchCodexQuota(): Promise<Quota | undefined> {
	const credentials = loadCodexCredentials();
	if (!credentials) return undefined;

	const controller = new AbortController();
	const timeout = setTimeout(() => controller.abort(), 10_000);
	try {
		const headers: Record<string, string> = {
			Authorization: `Bearer ${credentials.accessToken}`,
			Accept: "application/json",
		};
		if (credentials.accountId) headers["ChatGPT-Account-Id"] = credentials.accountId;

		const response = await fetch("https://chatgpt.com/backend-api/wham/usage", {
			headers,
			signal: controller.signal,
		});
		if (!response.ok) return undefined;

		const data = (await response.json()) as CodexUsageResponse;
		return quotaFromWindow(sessionWindow(data.rate_limit));
	} catch {
		return undefined;
	} finally {
		clearTimeout(timeout);
	}
}

function modelName(id: string): string {
	const match = id.match(/^gpt-(\d+(?:\.\d+)?)-([a-z]+)$/i);
	if (!match) return id.toLowerCase();
	const [, version = "", family = ""] = match;
	return `${family.toLowerCase()} ${version}`;
}

function git(cwd: string, ...args: string[]): string {
	return execFileSync("git", ["-C", cwd, "--no-optional-locks", ...args], {
		encoding: "utf8",
		stdio: ["ignore", "pipe", "ignore"],
	}).trim();
}

function readGitStatus(cwd: string): GitStatus {
	try {
		const output = git(cwd, "rev-parse", "--path-format=absolute", "--git-common-dir", "--git-dir", "--show-toplevel");
		const [commonDir = "", gitDir = "", topLevel = ""] = output.split("\n");
		const repository = basename(commonDir.replace(/\/\.git$/, ""));
		const worktree = gitDir !== commonDir ? basename(topLevel) : "";
		const location = worktree && worktree !== repository ? `${repository}/${worktree}` : repository;
		const counts = git(cwd, "rev-list", "--count", "--left-right", "@{upstream}...@");
		const [behind = "0", ahead = "0"] = counts.split("\t");
		return { location, ahead: Number(ahead), behind: Number(behind) };
	} catch {
		return { location: basename(cwd), ahead: 0, behind: 0 };
	}
}

function usageColor(percent: number): "error" | "warning" | "dim" {
	return percent >= 80 ? "error" : percent >= 50 ? "warning" : "dim";
}

function resetIn(seconds: number): string {
	const minutes = Math.max(0, Math.floor(seconds / 60));
	return minutes >= 60 ? `${Math.floor(minutes / 60)}h ${minutes % 60}m` : `${minutes}m`;
}

function sanitizeStatus(text: string): string {
	return text.replace(/[\r\n\t]/g, " ").replace(/ +/g, " ").trim();
}

export default function (pi: ExtensionAPI) {
	let quota: Quota | undefined;
	let requestRender: (() => void) | undefined;
	let quotaTimer: ReturnType<typeof setInterval> | undefined;
	let gitTimer: ReturnType<typeof setInterval> | undefined;
	let refreshing = false;

	function setQuota(next: Quota | undefined) {
		if (!next) return;
		quota = { ...next, resetAt: next.resetAt ?? quota?.resetAt };
		requestRender?.();
	}

	pi.on("after_provider_response", (event, ctx) => {
		if (ctx.model?.provider !== "openai-codex") return;
		setQuota(quotaFromHeaders(event.headers));
	});

	async function refreshCodexQuota(): Promise<void> {
		if (refreshing) return;
		refreshing = true;
		try {
			setQuota(await fetchCodexQuota());
		} finally {
			refreshing = false;
		}
	}

	pi.on("message_end", (event, ctx) => {
		if (event.message.role !== "assistant" || ctx.model?.provider !== "openai-codex") return;
		void refreshCodexQuota();
	});

	pi.on("session_shutdown", () => {
		if (quotaTimer) clearInterval(quotaTimer);
		if (gitTimer) clearInterval(gitTimer);
		quotaTimer = undefined;
		gitTimer = undefined;
		requestRender = undefined;
	});

	pi.on("session_start", (_event, ctx) => {
		if (ctx.mode !== "tui") return;

		void refreshCodexQuota();
		quotaTimer = setInterval(() => void refreshCodexQuota(), 5 * 60_000);
		const cwd = ctx.sessionManager.getCwd();
		let gitStatus = readGitStatus(cwd);
		const refreshGitStatus = () => {
			gitStatus = readGitStatus(cwd);
			requestRender?.();
		};
		gitTimer = setInterval(refreshGitStatus, 5_000);

		ctx.ui.setFooter((tui, theme, footerData) => {
			requestRender = () => tui.requestRender();
			const unsub = footerData.onBranchChange(refreshGitStatus);

			return {
				dispose: () => {
					unsub();
					requestRender = undefined;
				},
				invalidate() {},
				render(width: number): string[] {
					const items: string[] = [];
					if (ctx.model) items.push(theme.fg("dim", modelName(ctx.model.id)));

					if (ctx.model?.reasoning) {
						items.push(theme.fg("dim", pi.getThinkingLevel() || "off"));
					}

					const contextPercent = ctx.getContextUsage()?.percent;
					if (contextPercent !== null && contextPercent !== undefined) {
						const percent = Math.round(contextPercent);
						items.push(`${theme.fg("dim", "ctx ")}${theme.fg(usageColor(percent), `${percent}%`)}`);
					}

					if (ctx.model?.provider === "openai-codex" && quota) {
						const now = Math.floor(Date.now() / 1000);
						const expired = quota.resetAt !== undefined && quota.resetAt <= now;
						const percent = expired ? 0 : Math.round(quota.usedPercent);
						if (percent >= 50) {
							const reset = quota.resetAt === undefined ? "" : `${resetIn(quota.resetAt - now)} `;
							items.push(`${theme.fg("dim", reset)}${theme.fg(usageColor(percent), `${percent}%`)}`);
						}
					}

					const branch = footerData.getGitBranch();
					const arrows = [gitStatus.ahead > 0 ? `↑${gitStatus.ahead}` : "", gitStatus.behind > 0 ? `↓${gitStatus.behind}` : ""]
						.filter(Boolean)
						.join(" ");
					items.push(theme.fg("dim", [gitStatus.location, branch, arrows].filter(Boolean).join(" ")));

					const statuses = Array.from(footerData.getExtensionStatuses().entries())
						.filter(([name]) => name !== "mcp")
						.sort(([a], [b]) => a.localeCompare(b))
						.map(([, text]) => sanitizeStatus(text))
						.filter(Boolean);
					items.push(...statuses);

					const line = items.join(theme.fg("dim", " · "));
					return [truncateToWidth(line, width, theme.fg("dim", "..."))];
				},
			};
		});
	});
}
