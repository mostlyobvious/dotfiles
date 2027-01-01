import json
import sys
from pathlib import Path
from tempfile import NamedTemporaryFile

import tomlkit


def replace(path, text):
    with NamedTemporaryFile("w", dir=path.parent, delete=False) as output:
        output.write(text)
    Path(output.name).replace(path)


config, upstream, rules = map(Path, sys.argv[1:4])
hooks = config.with_name("hooks.json")
for path in [config, hooks]:
    if path.is_symlink():
        sys.exit(f"Refusing to replace linked Codex settings at {path}")

config.parent.mkdir(parents=True, exist_ok=True)
original = config.read_text() if config.exists() else ""
settings = tomlkit.parse(original)
if settings.get("approval_policy") == "on-request":
    del settings["approval_policy"]
settings["approvals_reviewer"] = "auto_review"
settings.setdefault("features", {})["omit_skill_descriptions"] = False
settings.setdefault("tui", {})["status_line"] = [
    "model", "reasoning", "context-used", "five-hour-limit", "current-dir", "git-branch"
]
settings.setdefault("auto_review", {})["policy"] = upstream.read_text() + "\n" + rules.read_text()

if sys.argv[4:] == ["--otel"]:
    otel = settings.setdefault("otel", {})
    for signal in ("exporter", "trace_exporter", "metrics_exporter"):
        otel[signal] = {"otlp-grpc": {"endpoint": "http://127.0.0.1:4317"}}
    otel.setdefault("resource_attributes", {})["agent.harness"] = "codex"
    otel.setdefault("tool_result", {})["max_bytes"] = 0

document = json.loads(hooks.read_text()) if hooks.exists() else {}
events = document.setdefault("hooks", {})
registrations = {
    "agent-guard": {
        "PreToolUse": "^Bash$|^mcp__.*[Ll]inear__",
        "PostToolUse": "^(Bash|apply_patch)$",
        "UserPromptSubmit": None,
        "PostCompact": None,
        "SessionEnd": None,
    },
    "agent-worktree": {
        "SessionStart": None,
        "UserPromptSubmit": None,
        "PostToolUse": "^Bash$",
        "Stop": None,
        "SessionEnd": None,
    },
}
changed = False
for executable, matchers in registrations.items():
    command = f'"$HOME/.codex/{executable}" --codex'
    for event, matcher in matchers.items():
        groups = events.setdefault(event, [])
        group = {"hooks": [{"type": "command", "command": command}]}
        if matcher:
            group["matcher"] = matcher
        if group not in groups:
            groups.append(group)
            changed = True

updated = tomlkit.dumps(settings)
if updated != original:
    replace(config, updated)
if changed:
    replace(hooks, json.dumps(document, indent=2) + "\n")
