#!/usr/bin/env python3
from pathlib import Path
import json

folder = Path(__file__).resolve().parent.parent / "Examples"
demo = {
    "mcpServers": {
        "idia": {
            "command": "/Applications/IDIA by IORA.app/Contents/MacOS/idia-mcp",
            "args": ["--root", str((folder / "Shared").resolve()), "--allow", "idia_redact", "--ask", "idia_read_file"]
        }
    }
}
(folder / "IDIA-demo.json").write_text(json.dumps(demo,ensure_ascii=False,indent=2)+"\n", encoding="utf-8")
