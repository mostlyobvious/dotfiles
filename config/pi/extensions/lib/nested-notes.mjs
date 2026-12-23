// A nested call's result reaches only the calling script, which may drop it.
export function nestedNotes() {
	const pending = new Map();

	function add(callId, text) {
		pending.set(callId, [...(pending.get(callId) ?? []), text]);
	}

	function settle(event, reminder) {
		const notes = pending.get(event.toolCallId) ?? [];
		pending.delete(event.toolCallId);
		if (reminder) notes.push(reminder);

		if (event.parentToolCallId) {
			for (const note of notes) add(event.parentToolCallId, note);
			return [];
		}

		const shown = event.content.map((part) => part.text ?? "").join("\n");
		return [...new Set(notes)].filter((note) => !shown.includes(note));
	}

	return { add, settle };
}
