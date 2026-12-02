#!/usr/bin/env python3
"""Copy the persona prompt block from dev/system_prompt.md to assets/prompt/system.txt."""
import re
from pathlib import Path
root = Path(__file__).resolve().parent.parent
m = re.search(r"````text PROMPT\n(.*?)\n````", (root / "dev/system_prompt.md").read_text(), re.S)
(root / "assets/prompt/system.txt").write_text(m.group(1) + "\n")
print("ok", len(m.group(1)), "chars")
