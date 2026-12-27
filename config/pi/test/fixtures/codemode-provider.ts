import { createAssistantMessageEventStream } from "@earendil-works/pi-ai";

export default function (pi) {
	let first = true;
	pi.registerProvider("codemode-test", {
		baseUrl: "http://localhost",
		apiKey: "test",
		api: "codemode-test",
		models: [{ id: "test", name: "Test", input: ["text"] }],
		streamSimple(model) {
			const call = {
				type: "toolCall", name: "codemode", id: "script",
				arguments: { code: process.env.PI_TEST_CODE },
			};
			const message = {
				role: "assistant",
				content: first ? [call] : [],
				api: model.api,
				provider: model.provider,
				model: model.id,
				usage: {
					input: 0, output: 0, cacheRead: 0, cacheWrite: 0, totalTokens: 0,
					cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0 },
				},
				stopReason: first ? "toolUse" : "stop",
				timestamp: Date.now(),
			};
			const stream = createAssistantMessageEventStream();
			stream.push({ type: "start", partial: { ...message, content: [] } });
			if (first) stream.push({ type: "toolcall_end", contentIndex: 0, toolCall: call, partial: message });
			stream.push({ type: "done", reason: message.stopReason, message });
			first = false;
			return stream;
		},
	});
}
