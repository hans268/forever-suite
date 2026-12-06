"""Fail unless the PR title is a Conventional Commit with an allowed type and scope."""
import re
import sys

TYPES = "feat|fix|perf|refactor|test|docs|ci|build|chore"
SCOPES = "core|disenchant|planner|app|ci|docs"
PATTERN = re.compile(rf"^({TYPES})\(({SCOPES})\)!?: \S.{{0,70}}$")

def main(title: str) -> int:
    if PATTERN.match(title):
        return 0
    print(f"PR title must look like 'feat(disenchant): summary' (types: {TYPES}; scopes: {SCOPES}). Got: {title!r}")
    return 1

if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else ""))
