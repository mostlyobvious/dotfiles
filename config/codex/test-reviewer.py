import json
import subprocess
import sys
import tempfile
import tomllib
from pathlib import Path

with tempfile.TemporaryDirectory() as home:
    config = Path(home) / ".codex/config.toml"
    command = [sys.argv[1], str(config)]
    subprocess.run(command, check=True)
    defaults = tomllib.loads(config.read_text())
    assert defaults["approvals_reviewer"] == "auto_review"
    assert "approval_policy" not in defaults
    policy = defaults["auto_review"]["policy"]
    assert policy.startswith(Path(sys.argv[2]).read_text())
    assert "git merge --ff-only" in policy and "exact `go`" in policy

    config.write_text("""# personal settings
model = "local"
approval_policy = "on-request"
approvals_reviewer = "user"
[features]
omit_skill_descriptions = true
steer = true
[tui]
theme = "base16"
status_line = ["model"]
[projects."/work"]
trust_level = "trusted"
[hooks.state.example]
enabled = true
[auto_review]
policy = "old"
""")
    subprocess.run(command, check=True)
    updated = config.read_text()
    assert tomllib.loads(updated) == {
        **defaults,
        "model": "local",
        "features": {"omit_skill_descriptions": False, "steer": True},
        "tui": {
            "theme": "base16",
            "status_line": [
                "model", "reasoning", "context-used", "five-hour-limit", "current-dir", "git-branch"
            ],
        },
        "projects": {"/work": {"trust_level": "trusted"}},
        "hooks": {"state": {"example": {"enabled": True}}},
    }
    assert "# personal settings" in updated
    assert config.stat().st_mode & 0o777 == 0o600
    subprocess.run(command, check=True)
    assert config.read_text() == updated
    assert "otel" not in defaults

    subprocess.run([*command, "--otel"], check=True)
    enabled = config.read_text()
    otel = tomllib.loads(enabled)["otel"]
    for signal in ("exporter", "trace_exporter", "metrics_exporter"):
        assert otel[signal]["otlp-grpc"]["endpoint"] == "http://127.0.0.1:4317"
    assert otel["resource_attributes"]["agent.harness"] == "codex"
    assert otel["tool_result"]["max_bytes"] == 0
    subprocess.run([*command, "--otel"], check=True)
    assert config.read_text() == enabled

with tempfile.TemporaryDirectory() as home:
    config = Path(home) / "config.toml"
    hooks = config.with_name("hooks.json")
    cctop = {"hooks": [{"type": "command", "command": "cctop-shim PreToolUse"}]}
    hooks.write_text(json.dumps({"hooks": {"PreToolUse": [cctop]}}))
    for _ in range(2):
        subprocess.run([sys.argv[1], str(config)], check=True)
    events = json.loads(hooks.read_text())["hooks"]
    existing, guard = events["PreToolUse"]
    assert existing == cctop
    assert "Bash" in guard["matcher"]
    assert guard["hooks"][0]["command"].endswith(" --codex")
    assert "apply_patch" in events["PostToolUse"][0]["matcher"]
    def registered(executable):
        return sorted(
            event
            for event, groups in events.items()
            for group in groups
            for hook in group["hooks"]
            if executable in hook["command"]
        )

    assert registered("agent-guard") == [
        "PostCompact", "PostToolUse", "PreToolUse", "SessionEnd", "UserPromptSubmit"
    ]
    assert registered("agent-worktree") == [
        "PostToolUse", "SessionEnd", "SessionStart", "Stop", "UserPromptSubmit"
    ]
