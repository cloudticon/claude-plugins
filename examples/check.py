#!/usr/bin/env python3
"""Check that the code in the README and the skills works with the real ct.

    python3 examples/check.py [--ct BINARY]

1. Every ts block must appear, as consecutive lines, in a file of a project in
   examples/ (leading and trailing white space of a line does not count). In
   authoring/examples.md the json and yaml blocks (values files) must as well.
   Blocks that cannot be rendered are listed in EXCEPTIONS with the reason.
2. `ct check` must pass for every project and all its values files. A project
   that is wrong on purpose has a file `expected-codes`, one diagnostic code
   per line; ct must then fail with exactly these codes.

Imports are downloaded from GitHub into the ct package cache ($CT_CACHE_DIR).
"""
import argparse
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

EXAMPLES = Path(__file__).resolve().parent
ROOT = EXAMPLES.parent
VALUES_DOC = "plugins/ct/skills/authoring/examples.md"

CODE = (".ct", ".ts")
SUFFIXES = {"ts": CODE, "typescript": CODE}
VALUES_SUFFIXES = {"json": (".json",), "yaml": (".yaml", ".yml"), "yml": (".yaml", ".yml")}

# (document, first line of the block) -> why no project renders it.
EXCEPTIONS = {
    ("plugins/ct/skills/dev/SKILL.md", "// dev.ct"):
        "dev.ct is read only by ct dev, which needs a cluster",
    ("plugins/ct/skills/dev/reference.md", "interface SyncRule {"):
        "type declarations that ct types --dev writes, not package code",
}


def stripped(text):
    return [line.strip() for line in text.splitlines()]


def blocks(doc):
    """Yields (line number, language, lines) of every fenced block of a Markdown file."""
    fence = None
    for number, line in enumerate(stripped(doc.read_text(encoding="utf-8")), 1):
        if fence is None:
            opening = re.match(r"(`{3,}|~{3,})\s*([^\s`]*)[^`]*$", line)
            if opening:
                fence, language, start, body = opening[1], opening[2].lower(), number, []
        elif line.startswith(fence) and not line.strip(fence[0]):
            yield start, language, body
            fence = None
        else:
            body.append(line)
    if fence is not None:
        yield start, language, body


def contains(lines, block):
    return any(lines[i:i + len(block)] == block for i in range(len(lines) - len(block) + 1))


def check_coverage(projects):
    problems = []
    files = [
        (project, path, stripped(path.read_text(encoding="utf-8")))
        for project in projects
        for path in sorted(project.rglob("*"))
        if path.is_file() and path.suffix in CODE + (".json", ".yaml", ".yml")
    ]
    used, excused = set(), set()
    for doc in [ROOT / "README.md", *sorted((ROOT / "plugins/ct").rglob("*.md"))]:
        name = doc.relative_to(ROOT).as_posix()
        suffixes = {**SUFFIXES, **VALUES_SUFFIXES} if name == VALUES_DOC else SUFFIXES
        for line, language, block in blocks(doc):
            if language not in suffixes:
                continue
            where = f"{name}:{line}"
            if not any(block):
                problems.append(f"{where}: empty {language} block")
                continue
            matches = [
                (project, path) for project, path, lines in files
                if path.suffix in suffixes[language] and contains(lines, block)
            ]
            key = (name, block[0])
            if matches:
                if language in SUFFIXES:
                    used.update(project for project, _ in matches)
                print(f"{where}: {', '.join(path.relative_to(ROOT).as_posix() for _, path in matches)}")
            elif key in EXCEPTIONS and key not in excused:
                excused.add(key)
                print(f"{where}: not rendered, {EXCEPTIONS[key]}")
            else:
                problems.append(
                    f"{where}: this {language} block is in no project of examples/; "
                    "make the same change there, or add a project with it")
    for key in EXCEPTIONS:
        if key not in excused:
            problems.append(f"{key[0]}: unused exception for the block starting with {key[1]!r}; "
                            "remove it from examples/check.py")
    for project in projects:
        if project not in used:
            problems.append(f"{project.relative_to(ROOT).as_posix()}: no ts block of the README or the skills "
                            "is in this project; update it or remove it")
    return problems


def check_render(ct, project):
    """Runs ct check on a project; returns what is wrong, or None."""
    expected_file = project / "expected-codes"
    command = [ct, "check", str(project)]
    if not expected_file.exists():
        run = subprocess.run(command, capture_output=True, text=True)
        return None if run.returncode == 0 else (run.stdout + run.stderr).strip()

    expected = sorted(set(expected_file.read_text(encoding="utf-8").split()))
    if not expected:
        return "expected-codes is empty"
    run = subprocess.run(command + ["--error-format", "json"], capture_output=True, text=True)
    output = (run.stdout + run.stderr).strip()
    try:
        variants = json.loads(run.stdout)["variants"]
        codes = sorted({error["code"] for variant in variants for error in variant.get("errors") or []})
    except (ValueError, KeyError, TypeError):
        return f"unexpected output of ct check --error-format json:\n{output}"
    if codes != expected or run.returncode != 1:
        return f"expected {expected} and exit code 1, got {codes} and exit code {run.returncode}:\n{output}"
    return None


def main():
    parser = argparse.ArgumentParser(description="Check the code in the README and the skills with ct.")
    parser.add_argument("--ct", default="ct", help="ct binary (default: ct from PATH)")
    args = parser.parse_args()
    if shutil.which(args.ct) is None:
        parser.error(f"ct binary {args.ct!r} not found; pass --ct or install ct")

    projects = sorted(path for path in EXAMPLES.iterdir() if path.is_dir() and path.name != "__pycache__")
    problems = check_coverage(projects)
    for project in projects:
        name = project.relative_to(ROOT).as_posix()
        problem = check_render(args.ct, project)
        print(f"{name}: {'FAILED' if problem else 'ok'}")
        if problem:
            problems.append(f"{name}: {problem}")

    if problems:
        print(f"\n{len(problems)} problem(s):", file=sys.stderr)
        for problem in problems:
            print(f"- {problem}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
