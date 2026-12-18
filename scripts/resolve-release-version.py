#!/usr/bin/env python3
"""Resolve and validate the release version for Developer ID notarized builds."""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

SEMVER = re.compile(r"(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)")
TAG_SEMVER = re.compile(r"v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)")
BUILD_NUMBER = re.compile(r"[1-9][0-9]*")
GIT_REPO_ENV_VARS = frozenset(
    {
        "GIT_DIR",
        "GIT_WORK_TREE",
        "GIT_COMMON_DIR",
        "GIT_INDEX_FILE",
        "GIT_OBJECT_DIRECTORY",
        "GIT_ALTERNATE_OBJECT_DIRECTORIES",
        "GIT_PREFIX",
    }
)


def run_git(repo: Path, *args: str) -> subprocess.CompletedProcess[str]:
    env = {key: value for key, value in os.environ.items() if key not in GIT_REPO_ENV_VARS}
    return subprocess.run(
        ["git", *args],
        cwd=repo,
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )


def validate_build(build: str) -> str:
    if not BUILD_NUMBER.fullmatch(build):
        raise ValueError(
            f"Invalid build number {build!r}: must be a positive integer. "
            "Pass '<version> <build>' to specify a version."
        )
    return build


def validate_version(version: str) -> str:
    if not SEMVER.fullmatch(version):
        hint = " Omit the leading 'v'." if version.startswith("v") else ""
        raise ValueError(f"Invalid version {version!r}: must match <major>.<minor>.<patch>.{hint}")
    return version


def latest_version_tag(repo: Path) -> tuple[int, int, int] | None:
    result = run_git(repo, "for-each-ref", "--format=%(refname:lstrip=2)", "refs/tags")
    if result.returncode != 0:
        raise RuntimeError(result.stderr.strip() or "Failed to list git tags.")
    parsed = [
        (int(match.group(1)), int(match.group(2)), int(match.group(3)))
        for line in result.stdout.splitlines()
        if (match := TAG_SEMVER.fullmatch(line))
    ]
    return max(parsed) if parsed else None


def resolve_release(repo: Path, build: str, version: str | None = None) -> tuple[str, str, str]:
    validate_build(build)
    if version is not None:
        validate_version(version)

    head_result = run_git(repo, "rev-parse", "--verify", "--quiet", "HEAD")
    if head_result.returncode != 0:
        raise RuntimeError("Must run in a Git repository with at least one commit.")
    head_commit = head_result.stdout.strip()

    status_result = run_git(repo, "status", "--porcelain", "--untracked-files=all")
    if status_result.returncode != 0:
        raise RuntimeError(status_result.stderr.strip() or "Failed to inspect working tree.")
    if status_result.stdout.strip():
        raise RuntimeError(
            "Working tree has uncommitted changes; commit or clean changes before building."
        )

    if version is None:
        latest = latest_version_tag(repo)
        if latest is None:
            raise ValueError(
                "No v<major>.<minor>.<patch> tag found. "
                "Pass the initial version explicitly: <version> <build>."
            )
        major, minor, patch = latest
        resolved_version = f"{major}.{minor}.{patch + 1}"
    else:
        resolved_version = version

    tag_ref = f"refs/tags/v{resolved_version}"
    tag_exists = run_git(repo, "show-ref", "--verify", "--quiet", tag_ref).returncode == 0
    if tag_exists:
        tag_commit_result = run_git(
            repo, "rev-parse", "--verify", "--quiet", f"{tag_ref}^{{commit}}"
        )
        if tag_commit_result.returncode != 0:
            raise RuntimeError(f"Tag v{resolved_version} does not point to a commit.")
        tag_commit = tag_commit_result.stdout.strip()
        if tag_commit != head_commit:
            raise ValueError(
                f"Tag v{resolved_version} points to {tag_commit}, not HEAD ({head_commit}). "
                f"Check out v{resolved_version} to rebuild it, or choose a new version."
            )
        tag_status = "existing"
    else:
        tag_status = "new"

    return resolved_version, head_commit, tag_status


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Resolve and validate the release version for Developer ID notarized builds."
    )
    parser.add_argument("--repo", type=Path, default=Path("."), help="Path to the Git repository.")
    parser.add_argument("--build", required=True, help="Positive integer build number.")
    parser.add_argument(
        "--version",
        default=None,
        help="Optional explicit <major>.<minor>.<patch> version.",
    )
    args = parser.parse_args(argv)
    try:
        version, commit, tag_status = resolve_release(args.repo, args.build, args.version)
    except (ValueError, RuntimeError) as error:
        print(str(error), file=sys.stderr)
        return 1
    print(f"{version}\t{commit}\t{tag_status}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
