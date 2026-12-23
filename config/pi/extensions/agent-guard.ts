import { spawnSync } from "node:child_process";
import { resolve } from "node:path";
import {
	isBashToolResult,
	isEditToolResult,
	isReadToolResult,
	isToolCallEventType,
	isWriteToolResult,
	SessionManager,
} from "@earendil-works/pi-coding-agent";
import type { ExtensionAPI, ExtensionContext, ToolResultEvent } from "@earendil-works/pi-coding-agent";
import { Type } from "typebox";
import { worktreeEventForToolResult } from "./lib/agent-worktree-events.mjs";
import { nestedNotes } from "./lib/nested-notes.mjs";

const guardedSkillPath = /(?:^|\/)skills\/(change-writing|merge-request|commit)\/SKILL\.md$/;
const linearToolName = /^mcp__.*linear__/i;

function run(executable: string, event: Record<string, unknown>) {
	return spawnSync(executable, [], {
		input: JSON.stringify(event),
		encoding: "utf8",
	});
}

export default function (pi: ExtensionAPI) {
	const sessionId = `pi-${process.pid}-${Math.trunc(performance.timeOrigin)}`;
	const notes = nestedNotes();
	let pendingWorktree: string | undefined;
	let enteringWorktree = false;

	pi.registerCommand("enter-worktree-session", {
		description: "Move this session into its prepared worktree",
		handler: async (_args, ctx) => {
			const destination = pendingWorktree;
			pendingWorktree = undefined;
			if (!destination) return;

			const source = ctx.sessionManager.getSessionFile();
			if (!source) throw new Error("The current session has no file to move");

			const target = SessionManager.forkFrom(source, destination);
			const sessionFile = target.getSessionFile();
			if (!sessionFile) throw new Error("The worktree session has no file");

			enteringWorktree = true;
			const { cancelled } = await ctx.switchSession(sessionFile, {
				withSession: async (replacementCtx) => {
					await replacementCtx.sendMessage(
						{
							customType: "worktree-session",
							content: `Continue the current task from ${destination}. The session now runs in that worktree.`,
							display: true,
						},
						{ triggerTurn: true },
					);
				},
			});
			if (cancelled) enteringWorktree = false;
		},
	});

	pi.registerTool({
		name: "enter_worktree",
		label: "Enter Worktree",
		description: "Create or reuse a managed worktree for the current repository and move this session into it",
		parameters: Type.Object({
			name: Type.String({
				description: "Branch and worktree name",
				minLength: 1,
			}),
		}),
		executionMode: "sequential",
		async execute(_toolCallId, params, _signal, _onUpdate, ctx) {
			const result = run("agent-worktree", {
				hook_event_name: "WorktreeCreate",
				host: "pi",
				name: params.name,
				cwd: ctx.cwd,
			});
			if (result.error || result.status !== 0) {
				return {
					content: [{
						type: "text",
						text: result.stderr.trim() || result.error?.message || "agent-worktree failed",
					}],
					details: {},
					isError: true,
				};
			}

			const destination = result.stdout.trim();
			if (!destination) {
				return {
					content: [{ type: "text", text: "agent-worktree returned no destination" }],
					details: {},
					isError: true,
				};
			}

			pendingWorktree = destination;
			return {
				content: [{ type: "text", text: `Prepared ${destination}. Pi will continue there.` }],
				details: { destination },
				terminate: true,
			};
		},
	});

	pi.on("before_agent_start", (event, ctx) => {
		run("agent-worktree", {
			hook_event_name: "Heartbeat",
			session_id: sessionId,
			cwd: ctx.cwd,
		});
		if (event.messageType !== "user") return;
		run("agent-guard", {
			hook_event_name: "UserPromptSubmit",
			host: "pi",
			session_id: sessionId,
			prompt: event.prompt,
		});
	});

	pi.on("tool_call", (event, ctx) => {
		let toolInput: Record<string, unknown>;
		if (isToolCallEventType("bash", event)) {
			toolInput = { command: event.input.command };
		} else if (linearToolName.test(event.toolName)) {
			toolInput = event.input as Record<string, unknown>;
		} else {
			return;
		}

		const result = run("agent-guard", {
			hook_event_name: "PreToolUse",
			host: "pi",
			session_id: sessionId,
			tool_name: event.toolName,
			tool_input: toolInput,
			cwd: ctx.cwd,
			model: ctx.model?.id,
		});
		if (result.status === 0) return;

		const reason = result.stderr.trim().replace(/^BLOCKED:\s*/, "") || "agent-guard failed";
		if (event.parentToolCallId) notes.add(event.parentToolCallId, reason);
		return { block: true, reason };
	});

	function reminderFor(event: ToolResultEvent, ctx: ExtensionContext): string | undefined {
		let toolName: string;
		let toolInput: Record<string, unknown>;
		if (isBashToolResult(event)) {
			toolName = "Bash";
			toolInput = { command: event.input.command };
			run("agent-worktree", worktreeEventForToolResult({
				tool: "bash",
				isError: event.isError,
				command: event.input.command,
				cwd: ctx.cwd,
				sessionId,
			}));
		} else {
			run("agent-worktree", worktreeEventForToolResult({ tool: "other", cwd: ctx.cwd, sessionId }));
			if (isWriteToolResult(event)) {
				toolName = "Write";
				toolInput = { file_path: resolve(ctx.cwd, event.input.path) };
			} else if (isEditToolResult(event)) {
				toolName = "Edit";
				toolInput = { file_path: resolve(ctx.cwd, event.input.path) };
			} else if (isReadToolResult(event) && guardedSkillPath.test(event.input.path)) {
				toolName = "Skill";
				toolInput = { skill: event.input.path.match(guardedSkillPath)?.[1] };
			} else {
				return;
			}
		}
		if (event.isError) return;

		const result = run("agent-guard", {
			hook_event_name: "PostToolUse",
			host: "pi",
			session_id: sessionId,
			tool_name: toolName,
			tool_input: toolInput,
			cwd: ctx.cwd,
		});
		if (!result.stdout) return;

		const output = JSON.parse(result.stdout);
		const reminder = output.hookSpecificOutput?.additionalContext;
		return typeof reminder === "string" ? reminder : undefined;
	}

	pi.on("tool_result", (event, ctx) => {
		const added = notes.settle(event, reminderFor(event, ctx));
		if (added.length === 0) return;

		return {
			content: [...event.content, ...added.map((text) => ({ type: "text" as const, text }))],
			structuredContent: event.structuredContent,
		};
	});

	pi.on("agent_settled", (_event, ctx) => {
		run("agent-worktree", {
			hook_event_name: "Stop",
			session_id: sessionId,
			cwd: ctx.cwd,
		});
		if (!pendingWorktree) return;
		pi.sendUserMessage("/enter-worktree-session", { expandPromptTemplates: true });
	});

	pi.on("session_compact", () => {
		run("agent-guard", {
			hook_event_name: "PostCompact",
			session_id: sessionId,
		});
	});

	pi.on("session_shutdown", (event) => {
		if (event.reason !== "reload" && !enteringWorktree) {
			run("agent-guard", {
				hook_event_name: "SessionEnd",
				session_id: sessionId,
			});
		}
		if (event.reason !== "quit") return;
		run("agent-worktree", {
			hook_event_name: "SessionEnd",
			session_id: sessionId,
		});
	});
}
