"""ToS guard: auction purchase APIs may be called from one file only (the core AH queue).

Any other Lua file that names a purchase API fails CI, so every buy goes through
the one choke point that enforces one buy per hardware press and the session caps.
"""
import pathlib
import re
import sys

ALLOWED = {pathlib.PurePosixPath("addon/ForeverSuite/AH.lua")}
BUY_APIS = re.compile(r"\b(PlaceBid|StartCommoditiesPurchase|ConfirmCommoditiesPurchase|PostItem|PostCommodity)\b")

def main(root: str) -> int:
    bad = 0
    for path in pathlib.Path(root).rglob("*.lua"):
        rel = pathlib.PurePosixPath(path.as_posix())
        if "spec" in rel.parts or rel in ALLOWED:
            continue
        for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if BUY_APIS.search(line.split("--", 1)[0]):
                print(f"{rel}:{n}: auction purchase/post API outside addon/ForeverSuite/AH.lua")
                bad += 1
    return 1 if bad else 0

if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "addon"))
