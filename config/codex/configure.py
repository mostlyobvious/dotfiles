import sys
from pathlib import Path
from tempfile import NamedTemporaryFile

import tomlkit

config, upstream, rules = map(Path, sys.argv[1:])
if config.is_symlink():
    sys.exit(f"Refusing to replace linked Codex settings at {config}")

config.parent.mkdir(parents=True, exist_ok=True)
original = config.read_text() if config.exists() else ""
settings = tomlkit.parse(original)
settings["approval_policy"] = "on-request"
settings["approvals_reviewer"] = "auto_review"
settings.setdefault("auto_review", {})["policy"] = upstream.read_text() + "\n" + rules.read_text()
updated = tomlkit.dumps(settings)
if updated != original:
    with NamedTemporaryFile("w", dir=config.parent, delete=False) as output:
        output.write(updated)
    Path(output.name).replace(config)
