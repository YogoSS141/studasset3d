"""Check StudAsset3D links and optionally test a clean Codex installation."""

import argparse
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parent.parent
SKILL = ROOT / "skills" / "studasset3d"
LINK = re.compile(r"\]\((?:<([^>]+)>|([^\s)]+))(?:\s+\"[^\"]*\")?\)")


def github_anchors(page):
    headings = re.findall(r"^#{1,6}\s+(.+)$", page.read_text(encoding="utf-8"), re.MULTILINE)
    anchors = set()
    for heading in headings:
        slug = re.sub(r"[^\w -]", "", heading.lower()).replace(" ", "-")
        unique = slug
        suffix = 1
        while unique in anchors:
            unique = f"{slug}-{suffix}"
            suffix += 1
        anchors.add(unique)
    return anchors


def check_links():
    count = 0
    problems = []
    for page in [ROOT / "README.md", *sorted(SKILL.rglob("*.md"))]:
        in_fence = False
        for line_number, line in enumerate(page.read_text(encoding="utf-8").splitlines(), 1):
            if line.lstrip().startswith(("~~~", chr(96) * 3)):
                in_fence = not in_fence
                continue
            if in_fence:
                continue
            for wrapped, bare in LINK.findall(line):
                target = wrapped or bare
                link = urlsplit(target)
                if link.scheme or link.netloc:
                    continue
                count += 1
                destination = (page.parent / unquote(link.path)).resolve() if link.path else page
                if not destination.is_relative_to(ROOT) or not destination.exists():
                    problems.append(f"{page.relative_to(ROOT)}:{line_number}: missing {target}")
                elif link.fragment and destination.suffix == ".md":
                    if unquote(link.fragment) not in github_anchors(destination):
                        problems.append(f"{page.relative_to(ROOT)}:{line_number}: missing section {target}")
    if problems:
        raise ValueError("\n".join(problems))
    return count


def check_install():
    npx = shutil.which("npx.cmd" if sys.platform == "win32" else "npx")
    if not npx:
        raise ValueError("Install Node.js with npx before running the installation check.")
    expected = {path.relative_to(SKILL) for path in SKILL.rglob("*") if path.is_file()}
    with tempfile.TemporaryDirectory(prefix="studasset3d-package-") as temporary:
        subprocess.run(
            [npx, "--yes", "skills@latest", "add", str(ROOT), "--skill", "studasset3d",
             "--agent", "codex", "--copy", "--yes"],
            cwd=temporary,
            check=True,
            timeout=180,
        )
        installed = Path(temporary) / ".agents" / "skills" / "studasset3d"
        actual = {path.relative_to(installed) for path in installed.rglob("*") if path.is_file()}
        missing, extra = expected - actual, actual - expected
        different = {
            path for path in expected & actual
            if (SKILL / path).read_bytes() != (installed / path).read_bytes()
        }
        for label, paths in [("Missing", missing), ("Unexpected", extra), ("Changed", different)]:
            if paths:
                print(f"{label}: {', '.join(sorted(str(path) for path in paths))}", file=sys.stderr)
        if missing or extra or different:
            raise ValueError("The Codex installation differs from the source skill.")
    return len(expected)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--install", action="store_true", help="install with Skills CLI in a temporary directory")
    args = parser.parse_args()
    try:
        if not (SKILL / "SKILL.md").is_file():
            raise ValueError("The skill entry point is missing.")
        print(f"Checked {check_links()} internal Markdown links.", flush=True)
        if args.install:
            print(f"Verified all {check_install()} files in a fresh Codex installation.")
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        print(f"Package check failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
