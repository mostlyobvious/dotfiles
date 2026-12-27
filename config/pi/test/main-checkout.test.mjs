import assert from "node:assert/strict";
import test from "node:test";

import { mainCheckoutFor } from "../extensions/lib/main-checkout.mjs";

test("a worktree leads back to its repository's main checkout", () => {
	assert.equal(mainCheckoutFor("/home/me/Code/worktrees/shop/fix-cart", "/home/me"), "/home/me/Code/shop");
});

test("a directory inside a worktree leads back to the same checkout", () => {
	assert.equal(mainCheckoutFor("/home/me/Code/worktrees/shop/fix-cart/src", "/home/me"), "/home/me/Code/shop");
});

test("a main checkout has no worktree to leave", () => {
	assert.equal(mainCheckoutFor("/home/me/Code/shop", "/home/me"), undefined);
});
