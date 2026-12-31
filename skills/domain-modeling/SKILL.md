---
name: domain-modeling
description: Build and sharpen a project's domain model. Use when discussing codebase terminology, or recording or editing an ADR.
---

# Domain Modeling

Actively build and sharpen the project's domain model as you design. This is the *active* discipline: challenging terms, inventing edge-case scenarios, and writing decisions down the moment they crystallise.

## During the session

### Sharpen fuzzy language

When the user uses vague or overloaded terms, propose a precise canonical term. "You're saying 'account': do you mean the Customer or the User? Those are different things."

### Discuss concrete scenarios

When domain relationships are being discussed, stress-test them with specific scenarios. Invent scenarios that probe edge cases and force the user to be precise about the boundaries between concepts.

### Look for missing concepts

The concept that resolves a problem may have no name yet, in the code or among domain experts. Treat each signal below as a prompt to propose one, then test the proposal against a concrete scenario before adopting it.

| Signal | Try |
| --- | --- |
| Values always travel together (`start`, `days`) | Name the whole: `ReportingPeriod` |
| One term needs two definitions | Two terms, or two [bounded contexts](https://martinfowler.com/bliki/BoundedContext.html) |
| Different actors cause "the same" event | Two events: `PaymentWasMade`, `PaymentWasRegistered` |
| A setter or generic `update` changes state | A domain verb: `pay`, `promote` |

### Cross-reference with code

When the user states how something works, check whether the code agrees. If you find a contradiction, surface it: "Your code cancels entire Orders, but you just said partial cancellation is possible. Which is right?"

### Offer ADRs sparingly

Only offer to create an ADR when all three are true:

1. **Hard to reverse**: the cost of changing your mind later is meaningful
2. **Surprising without context**: a future reader will wonder "why did they do it this way?"
3. **The result of a real trade-off**: there were genuine alternatives and you picked one for specific reasons

If any of the three is missing, skip the ADR. Use the format in [ADR-FORMAT.md](./ADR-FORMAT.md).
