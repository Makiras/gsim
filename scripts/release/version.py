"""Resolve a master snapshot or the release requested by a merged PR."""

from datetime import datetime, timezone
import json
import os
import re
import subprocess


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()


def release_label(pr):
    labels = {label["name"] for label in pr["labels"]}
    selected = labels & {"release:major", "release:minor", "release:patch"}
    if len(selected) > 1:
        raise SystemExit(f"Choose at most one release label: {sorted(selected)}")
    return selected.pop().split(":")[1] if selected else None


def merged_label(sha, prs):
    merged = [
        pr for pr in prs
        if pr["merged_at"] and pr["base"]["ref"] == "master" and pr["merge_commit_sha"] == sha
    ]
    if len(merged) > 1:
        raise SystemExit(f"Multiple merged PRs for {sha}")
    return release_label(merged[0]) if merged else None


def next_version(sha, bump):
    # Only count stable versions on master's first-parent line. A delayed run
    # must never apply a new version to an ancestor of a newer release.
    history = git("rev-list", "--first-parent", "origin/master").splitlines()
    positions = {commit: i for i, commit in enumerate(history)}
    if sha not in positions:
        raise SystemExit("Release commit is not on master")
    versions = {}
    # Dereference annotated tags as well as lightweight ones in one git call.
    fmt = "%(refname:strip=2) %(objectname) %(*objectname)"
    for line in git("for-each-ref", f"--format={fmt}", "refs/tags/v*").splitlines():
        tag, *objects = line.split()
        target = objects[-1]
        match = re.fullmatch(r"v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)", tag)
        if match and target in positions:
            versions[tuple(map(int, match.groups()))] = target
    if not versions:
        return "0.1.0"
    latest = max(versions)
    if positions[versions[latest]] <= positions[sha]:
        raise SystemExit("This commit or a newer one is already tagged")
    major, minor, patch = latest
    return {
        "major": f"{major + 1}.0.0",
        "minor": f"{major}.{minor + 1}.0",
        "patch": f"{major}.{minor}.{patch + 1}",
    }[bump]


def resolve():
    sha = os.environ["GITHUB_SHA"]
    if git("rev-parse", "HEAD") != sha:
        raise SystemExit("Checkout does not match the event commit")
    dev = f"0.0.0.dev{os.environ['GITHUB_RUN_NUMBER']}+g{sha[:7]}"
    if os.environ["GITHUB_EVENT_NAME"] == "pull_request":
        with open(os.environ["GITHUB_EVENT_PATH"]) as event:
            release_label(json.load(event)["pull_request"])
        return dev, ""
    if os.environ["GITHUB_EVENT_NAME"] != "push" or os.environ["GITHUB_REF"] != "refs/heads/master":
        raise SystemExit("Only master pushes can release")
    url = f"repos/{os.environ['GITHUB_REPOSITORY']}/commits/{sha}/pulls"
    prs = json.loads(subprocess.check_output(["gh", "api", url]))
    bump = merged_label(sha, prs)
    if bump:
        version = next_version(sha, bump)
        return version, f"v{version}"
    date = datetime.fromtimestamp(int(git("show", "-s", "--format=%ct", sha)), timezone.utc)
    return dev, f"master-{date:%Y-%m-%d}-{sha[:7]}"


if __name__ == "__main__":
    version, tag = resolve()
    print(f"GSIM {version}, tag: {tag or '(PR build)'}")
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        print(f"version={version}", file=output)
        print(f"tag={tag}", file=output)
