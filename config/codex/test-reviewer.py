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
    assert defaults["approval_policy"] == "on-request"
    policy = defaults["auto_review"]["policy"]
    assert policy.startswith(Path(sys.argv[2]).read_text())
    assert "git merge --ff-only" in policy and "exact `go`" in policy

    config.write_text("""# personal settings
model = "local"
approvals_reviewer = "user"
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
        "projects": {"/work": {"trust_level": "trusted"}},
        "hooks": {"state": {"example": {"enabled": True}}},
    }
    assert "# personal settings" in updated
    assert config.stat().st_mode & 0o777 == 0o600
    subprocess.run(command, check=True)
    assert config.read_text() == updated
