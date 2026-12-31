import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { randomBytes } from "node:crypto";

const attribute = (key: string, stringValue: string) => ({ key, value: { stringValue } });
const resource = { attributes: [attribute("service.name", "pi"), attribute("agent.harness", "pi")] };
const time = () => String(Date.now()) + "000000";
const spanId = () => randomBytes(8).toString("hex");

async function send(signal: string, payload: unknown) {
	try {
		await fetch(`http://127.0.0.1:4318/v1/${signal}`, {
			method: "POST",
			headers: { "Content-Type": "application/json" },
			body: JSON.stringify(payload),
			signal: AbortSignal.timeout(1000),
		});
	} catch {
		// A stopped collector must not interrupt a turn.
	}
}

export default function (pi: ExtensionAPI) {
	if (process.env.PI_LOCAL_OTEL !== "1") return;

	const starts = new Map<string, string>();
	const tools: object[] = [];
	let traceId: string;
	let parentSpanId: string;
	let startTimeUnixNano: string;

	pi.on("turn_start", () => {
		starts.clear();
		tools.length = 0;
		traceId = randomBytes(16).toString("hex");
		parentSpanId = spanId();
		startTimeUnixNano = time();
	});

	pi.on("tool_execution_start", event => {
		starts.set(event.toolCallId, time());
	});

	pi.on("tool_execution_end", event => {
		const endTimeUnixNano = time();
		tools.push({
			traceId, parentSpanId, spanId: spanId(), name: "tool." + event.toolName,
			startTimeUnixNano: starts.get(event.toolCallId) ?? endTimeUnixNano, endTimeUnixNano,
			status: { code: event.isError ? 2 : 1 },
		});
	});

	pi.on("turn_end", (event, ctx) => {
		const endTimeUnixNano = time();
		const attributes = [
			attribute("session.id", process.env.PI_SESSION_ID ?? ctx.sessionManager.getSessionId()),
			attribute("gen_ai.request.model", ctx.model?.id ?? "unknown"),
		];
		const turn = { traceId, spanId: parentSpanId, name: "pi.turn", startTimeUnixNano, endTimeUnixNano, attributes };
		void send("traces", { resourceSpans: [{ resource, scopeSpans: [{ spans: [turn, ...tools] }] }] });

		if (event.message.role !== "assistant") return;
		const usage = event.message.usage;
		const metrics = (["input", "output"] as const).map(direction => ({
			name: "pi.tokens." + direction,
			sum: {
				aggregationTemporality: 1, isMonotonic: true,
				dataPoints: [{ startTimeUnixNano, timeUnixNano: endTimeUnixNano, asInt: String(usage[direction]) }],
			},
		}));
		void send("metrics", { resourceMetrics: [{ resource, scopeMetrics: [{ metrics }] }] });
	});
}
