import assert from "node:assert/strict";
import test from "node:test";
import register from "../extensions/telemetry.ts";

test("a Pi turn exports timings and token counts without tool input or output", (t) => {
	const handlers = {};
	const pi = { on: (name, handler) => { handlers[name] = handler; } };
	const previous = process.env.PI_LOCAL_OTEL;
	t.after(() => {
		if (previous === undefined) delete process.env.PI_LOCAL_OTEL;
		else process.env.PI_LOCAL_OTEL = previous;
	});
	delete process.env.PI_LOCAL_OTEL;
	register(pi);
	assert.deepEqual(handlers, {});

	const exports = {};
	t.mock.method(globalThis, "fetch", async (url, { body }) => { exports[url] = JSON.parse(body); });
	process.env.PI_LOCAL_OTEL = "1";
	register(pi);
	handlers.turn_start();
	const tool = { toolName: "read", toolCallId: "one", args: { path: "secret" } };
	handlers.tool_execution_start(tool);
	handlers.tool_execution_end({ ...tool, result: "secret", isError: true });
	handlers.turn_end({ message: { role: "assistant", content: "secret", usage: { input: 12, output: 4 } } },
		{ sessionManager: { getSessionId: () => "s1" }, model: { id: "test" } });

	const [trace] = exports["http://127.0.0.1:4318/v1/traces"].resourceSpans;
	const [turn, read] = trace.scopeSpans[0].spans;
	assert.equal(read.parentSpanId, turn.spanId);
	assert.equal(read.status.code, 2);
	assert.equal(trace.resource.attributes.find(a => a.key === "agent.harness").value.stringValue, "pi");
	const [batch] = exports["http://127.0.0.1:4318/v1/metrics"].resourceMetrics;
	assert.deepEqual(batch.scopeMetrics[0].metrics.map(m => m.sum.dataPoints[0].asInt), ["12", "4"]);
	assert.doesNotMatch(JSON.stringify(exports), /secret/);
});
