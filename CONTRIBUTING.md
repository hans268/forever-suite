# Workflow

Full workflow, approved by LO: https://claude.ai/artifact/XmRYMSXbxZF5txGNxTBNdT

- Trunk-based: short-lived `<owner>/<type>-<topic>` branches from `main`, squash-merged by LO only.
- PR titles are Conventional Commits: `type(scope): summary` (scopes: core, disenchant, planner, app, ci, docs).
- Reviews: owner persona + Warden (Rook also on AH queue/throttle code, Sage on pricing). Reviews are signed PR comments.
- Every PR adds a line under `[Unreleased]` in CHANGELOG.md, unless labelled `skip-changelog`.
- Suite layout: shared code in the core (`addon/ForeverSuite`); each feature area is a LoadOnDemand module that depends on it. A module never calls another module directly.
- Releases: `release/x.y` from main, version bump in every TOC and the app, in-game checklist with LO, tag `vx.y.z`. Hotfixes branch from the release branch and are cherry-picked to main.
