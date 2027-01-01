import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

const guard = fileURLToPath(new URL("../extensions/agent-guard.ts", import.meta.url));
const provider = fileURLToPath(new URL("./fixtures/codemode-provider.ts", import.meta.url));

function runPi(t, code, { files = {}, prompt = "Run the test script" } = {}) {
	const home = mkdtempSync(join(tmpdir(), "pi-codemode-"));
	t.after(() => rmSync(home, { recursive: true, force: true }));
	for (const [file, contents] of Object.entries(files)) writeFileSync(join(home, file), contents);

	const run = spawnSync("pi", [
		"--agent-dir", join(home, "agent"), "--no-session", "--no-mcp", "--no-approve",
		"--no-extensions", "--extension", "builtin:codemode", "--extension", guard, "--extension", provider,
		"--provider", "codemode-test", "--model", "test", "--tools", "+codemode",
		"--mode", "json", prompt,
	], {
		cwd: home,
		env: { ...process.env, HOME: home, PI_TEST_CODE: code },
		encoding: "utf8",
		timeout: 15_000,
	});
	assert.ifError(run.error);
	assert.equal(run.status, 0, run.stderr || run.stdout);
	const events = run.stdout.trim().split("\n").map((line) => JSON.parse(line));
	const result = events.find((event) => event.type === "tool_execution_end" && event.toolName === "codemode");
	assert.ok(result, run.stdout);
	assert.equal(result.isError, false, JSON.stringify(result));
	return {
		output: result.result.content.map((part) => part.text).join("\n"),
		read: (file) => readFileSync(join(home, file), "utf8"),
	};
}

test("codemode reports a blocked shell edit even when the script catches the error", (t) => {
	const { output, read } = runPi(t, `
try {
	await tools.bash({ command: "sed -i.bak 's/before/after/' note.txt" });
} catch {}
return "finished script";
`, { files: { "note.txt": "before\n" } });

	assert.equal(read("note.txt"), "before\n");
	assert.match(output, /finished script/);
	assert.match(output, /edits files through an in-place shell command/);
});

test("a push that failed needs another go", (t) => {
	const { output } = runPi(t, `
const outcomes = [];
for (const attempt of ["first", "second"]) {
	try {
		const result = await tools.bash({ command: "git push origin main" });
		outcomes.push(attempt + ": " + JSON.stringify(result));
	} catch (error) {
		outcomes.push(attempt + ": " + error.message);
	}
}
return outcomes.join("\\n");
`, { prompt: "go" });

	assert.match(output, /first: [^]*not a git repository/);
	assert.match(output, /second: [^]*Ask the user for exact 'go'/);
});

test("codemode can call bash but cannot switch worktrees", (t) => {
	const { output } = runPi(t, `
return ALL_TOOLS.map(({ name }) => name).sort().join("\\n");
`);

	assert.match(output, /^bash$/m);
	assert.doesNotMatch(output, /^(enter|exit)_worktree$/m);
});
