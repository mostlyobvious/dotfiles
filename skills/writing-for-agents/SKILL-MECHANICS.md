# Skill mechanics

Use [writing-for-agents](SKILL.md) for the instructions inside a skill.
Choose who can start the skill before writing its `description`.

## Invocation

Keep `name` and `description` in the YAML header of every shared `SKILL.md`.

- Choose a **model-invoked** skill when the agent should select it from a
  request or another skill needs to invoke it. Users can still invoke it by
  name. Leave the settings below unset and [describe the cases](SKILL.md#context-pointers)
  the name alone misses.
- A **user-invoked** skill starts only on explicit request. Write a one-line
  summary for the person choosing it. Set both options below so the choice
  holds across agents.

| Agent | Where to disable automatic selection | How to request `review-prose` |
| --- | --- | --- |
| [Claude Code](https://code.claude.com/docs/en/skills#control-who-invokes-a-skill) | `disable-model-invocation: true` in the [`SKILL.md` header](../review-prose/SKILL.md) | `/review-prose` |
| [Pi](https://github.com/earendil-works/pi/blob/main/packages/coding-agent/docs/skills.md) | Same `SKILL.md` header | `/skill:review-prose` |
| [Codex](https://learn.chatgpt.com/docs/build-skills#optional-metadata) | `allow_implicit_invocation: false` under `policy` in [`agents/openai.yaml`](../review-prose/agents/openai.yaml) | `$review-prose` |

A description costs context when the agent includes it in the model's skill
list. [Codex CLI](https://learn.chatgpt.com/docs/build-skills#skill-descriptions-in-codex-cli)
lists names and paths by default. These dotfiles enable descriptions, which
Codex can shorten to fit the list. Put the main use case first.

## Splitting by invocation

Split out a model-invoked skill when a [leading word](SKILL.md#leading-words)
in real requests should select it independently or another skill needs to
invoke it. Several skills can then use it as a shared reference. If two
user-invoked skills share instructions, put the common material in a plain
file and link to it from both.

## Router skills

When users have too many commands to remember, a **router skill** can list
the choices and explain when to use each one. Keep the router user-invoked
and let the user start the selected skill explicitly.
