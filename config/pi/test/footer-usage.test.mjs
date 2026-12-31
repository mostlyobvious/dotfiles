import assert from "node:assert/strict";
import test from "node:test";
import { quotaDisplay, usageColor } from "../../claude/plugins/statusline/hooks/usage.ts";

test("the quota appears at 50 percent and turns red at 80", () => {
	assert.equal(quotaDisplay(49, 7200, 0), undefined);
	assert.deepEqual(quotaDisplay(50, 7200, 60), { color: "warning", reset: "1h 59m ", label: "50%" });
	assert.deepEqual(quotaDisplay(80, undefined, 60), { color: "error", reset: "", label: "80%" });
	assert.equal(usageColor(49), undefined);
});

test("the previous window disappears at reset even before the next response", () => {
	assert.equal(quotaDisplay(95, 3600, 3600), undefined);
});
