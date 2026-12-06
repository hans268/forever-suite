"""Fail if a TOC does not target WoW Forever (16001), or a module is not a LoD dependent of the core."""
import pathlib
import sys

EXPECTED = "16001"

def main(root: str) -> int:
    tocs = list(pathlib.Path(root).rglob("*.toc"))
    if not tocs:
        print("no TOC files yet")
        return 0
    bad = 0
    for toc in tocs:
        lines = toc.read_text(encoding="utf-8").splitlines()
        iface = [ln.split(":", 1)[1].strip() for ln in lines if ln.startswith("## Interface:")]
        if not iface or EXPECTED not in [v.strip() for v in iface[0].split(",")]:
            print(f"{toc}: Interface must include {EXPECTED}, got {iface}")
            bad += 1
        name = toc.parent.name
        if name.startswith("ForeverSuite_"):
            meta = "\n".join(lines)
            if "## LoadOnDemand: 1" not in meta or "ForeverSuite" not in meta.split("## Dependencies:")[-1].splitlines()[0]:
                print(f"{toc}: modules need '## LoadOnDemand: 1' and '## Dependencies: ForeverSuite'")
                bad += 1
    return 1 if bad else 0

if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "addon"))
