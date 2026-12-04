"""Copy the plugin's gate QML into a work folder, adapting only what the stub modules can't express."""
import re
import shutil
import sys
from pathlib import Path

repo, work = Path(sys.argv[1]), Path(sys.argv[2])
work.mkdir(parents=True, exist_ok=True)
for f in ("Service.qml", "MonbanState.qml", "Lines.qml", "AsciiArt.qml", "Plural.js"):
    shutil.copy(repo / f, work / f)
for d in ("i18n", "assets"):
    (work / d).symlink_to(repo / d)
(work / "bin").mkdir(exist_ok=True)
(work / "Onboarding.qml").write_text("import QtQuick\nItem { property var service; signal finished(); signal dismissed() }\n")

p = work / "Service.qml"
s = p.read_text()
s = re.sub(r"^(\s*)WlrLayershell\.keyboardFocus: WlrKeyboardFocus\.None\s*$", r"\1kbFocus: 0", s, flags=re.M)
s = re.sub(r"^\s*WlrLayershell\.[A-Za-z]+:.*\n", "", s, flags=re.M)
s = s.replace("anchors { top: true; bottom: true; left: true; right: true }\n", "\n")
s = s.replace("screen: modelData", "scr: modelData")
# handles for the tests (ids are file-scoped)
ids = ["st", "lines", "gate", "negoWin", "lockScreen", "waitScreen", "monLine", "gateRelease", "gateSafety",
       "revealT", "thinkT", "caption", "cutAnim"]
missing = [i for i in ids if not re.search(r"\bid: %s\b" % i, s)]
if missing:
    sys.exit("gate-tests: Service.qml has no id " + ", ".join(missing))
s = s.replace("  Lines { id: lines }\n", "  Lines { id: lines }\n  readonly property var h: ({ %s })\n"
              % ", ".join(f"{i}: {i}" for i in ids), 1)
s = s.replace("OverlayWindow {\n    id: gate\n", 'OverlayWindow {\n    id: gate\n    objectName: "gate"\n', 1)
s = s.replace("OverlayWindow {\n    id: negoWin\n", 'OverlayWindow {\n    id: negoWin\n    objectName: "negoWin"\n', 1)
p.write_text(s)
