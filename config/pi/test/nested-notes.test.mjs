import assert from "node:assert/strict";
import test from "node:test";

import { nestedNotes } from "../extensions/lib/nested-notes.mjs";

const text = (value) => [{ type: "text", text: value }];

test("a direct call shows its own reminder", () => {
	const notes = nestedNotes();

	assert.deepEqual(notes.settle({ toolCallId: "push", content: text("pushed") }, "check the MR"), ["check the MR"]);
});

test("a nested reminder appears on the outer call, once", () => {
	const notes = nestedNotes();
	const nested = (id) => ({ toolCallId: id, parentToolCallId: "script", content: text("pushed") });

	assert.deepEqual(notes.settle(nested("script/1"), "check the MR"), []);
	assert.deepEqual(notes.settle(nested("script/2"), "check the MR"), []);
	assert.deepEqual(notes.settle({ toolCallId: "script", content: text("done") }), ["check the MR"]);
	assert.deepEqual(notes.settle({ toolCallId: "script", content: text("done") }), []);
});

test("a block the script swallowed appears on the outer call", () => {
	const notes = nestedNotes();
	notes.add("script", "use enter_worktree");

	assert.deepEqual(notes.settle({ toolCallId: "other", content: text("done") }), []);
	assert.deepEqual(notes.settle({ toolCallId: "script", content: text("done") }), ["use enter_worktree"]);
});

test("a block the script printed is not repeated", () => {
	const notes = nestedNotes();
	notes.add("script", "use enter_worktree");

	assert.deepEqual(notes.settle({ toolCallId: "script", content: text("Error: use enter_worktree") }), []);
});
