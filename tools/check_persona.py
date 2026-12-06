"""Fail unless a PR's branch prefix, commit authors/trailers, PR label and PR body name the same persona.

Usage: check_persona.py <head-branch> <base-sha> <head-sha> <labels-csv> <pr-body-file>
"""
import subprocess
import sys

PERSONAS = {"keel": "Keel", "rook": "Rook", "ledger": "Ledger", "sage": "Sage",
            "warden": "Warden", "forge": "Forge", "tally": "Tally", "lo": "LO"}

def git(*args: str) -> str:
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout

def main(branch: str, base: str, head: str, labels_csv: str, body_file: str) -> int:
    errors = []
    prefix = branch.split("/", 1)[0]
    persona = PERSONAS.get(prefix)
    if persona is None or "/" not in branch:
        print(f"Branch '{branch}' must start with a persona prefix: {', '.join(PERSONAS)}/")
        return 1
    author = "LO" if prefix == "lo" else f"{persona} (forever-suite)"
    for sha in git("rev-list", "--no-merges", f"{base}..{head}").split():
        name = git("log", "-1", "--format=%an", sha).strip()
        trailers = git("log", "-1", "--format=%(trailers:key=Persona,valueonly)", sha).split()
        if prefix != "lo" and name != author:
            errors.append(f"{sha[:8]}: author is '{name}', expected '{author}'")
        if trailers != [persona]:
            errors.append(f"{sha[:8]}: needs exactly one trailer 'Persona: {persona}', found {trailers}")
    labels = {s.strip() for s in labels_csv.split(",") if s.strip()}
    persona_labels = {lbl for lbl in labels if lbl.startswith("persona:")}
    if persona_labels != {f"persona:{prefix}"}:
        errors.append(f"PR labels must include exactly one persona label 'persona:{prefix}', found {sorted(persona_labels)}")
    with open(body_file, encoding="utf-8") as fh:
        body = fh.read()
    if f"Persona: {persona}" not in body:
        errors.append(f"PR description must contain the line 'Persona: {persona}' (kept in the squash commit)")
    for e in errors:
        print(e)
    return 1 if errors else 0

if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:6]))
