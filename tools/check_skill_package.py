"""Check StudAsset3D links, test installation, or update the active Codex skill."""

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
    with tempfile.TemporaryDirectory(prefix="studasset3d-package-") as temporary:
        subprocess.run(
            [npx, "--yes", "skills@latest", "add", str(ROOT), "--skill", "studasset3d",
             "--agent", "codex", "--copy", "--yes"],
            cwd=temporary,
            check=True,
            timeout=180,
        )
        installed = Path(temporary) / ".agents" / "skills" / "studasset3d"
        return verify_copy(installed)


def file_names(directory):
    return {path.relative_to(directory) for path in directory.rglob("*") if path.is_file()}


def copy_differences(installed):
    expected, actual = file_names(SKILL), file_names(installed)
    changed = {
        path for path in expected & actual
        if (SKILL / path).read_bytes() != (installed / path).read_bytes()
    }
    return [("Missing", expected - actual), ("Unexpected", actual - expected), ("Changed", changed)]


def verify_copy(installed):
    issues = [
        f"{label}: {', '.join(sorted(str(path) for path in paths))}"
        for label, paths in copy_differences(installed) if paths
    ]
    if issues:
        raise ValueError("The Codex copy differs from the source skill.\n" + "\n".join(issues))
    return len(file_names(SKILL))


def sync_codex(skills_dir):
    skills_dir = skills_dir.expanduser().resolve()
    active = skills_dir / SKILL.name
    if active.resolve() == SKILL.resolve():
        return f"Codex already uses the source skill at {active}."
    if active.is_symlink() or (active.exists() and (not active.is_dir() or active.resolve() != active)):
        raise ValueError(f"Expected a regular skill directory at {active}.")
    if SKILL.resolve().is_relative_to(active.resolve()) or active.is_relative_to(ROOT):
        raise ValueError("Choose a Codex skills directory outside the source repository.")

    skills_dir.mkdir(parents=True, exist_ok=True)
    backups = skills_dir.parent / "skill-backups" / SKILL.name
    backups.mkdir(parents=True, exist_ok=True)
    lock = backups / "sync.lock"
    try:
        lock.mkdir()
    except FileExistsError as error:
        raise ValueError(f"A sync lock already exists at {lock}.") from error

    try:
        if not any(paths for _, paths in copy_differences(active)):
            return f"Verified all {len(file_names(SKILL))} files. Codex is up to date at {active}."

        transaction = Path(tempfile.mkdtemp(prefix="sync-", dir=backups))
        candidate = transaction / "incoming"
        backup = transaction / "previous"
        shutil.copytree(SKILL, candidate)
        count = verify_copy(candidate)
        try:
            if active.exists():
                active.rename(backup)
            candidate.rename(active)
        except BaseException:
            if backup.exists() and not active.exists():
                backup.rename(active)
            raise

        message = f"Verified and installed all {count} files at {active}."
        if backup.exists():
            message += f" Previous local copy: {backup}."
        else:
            transaction.rmdir()
        return message
    finally:
        lock.rmdir()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--install", action="store_true", help="install with Skills CLI in a temporary directory")
    parser.add_argument("--sync-codex", action="store_true", help="replace the active Codex copy with the verified repo skill")
    parser.add_argument("--codex-skills-dir", type=Path, default=Path.home() / ".agents" / "skills",
                        help="Codex skills parent for --sync-codex")
    args = parser.parse_args()
    try:
        if not (SKILL / "SKILL.md").is_file():
            raise ValueError("The skill entry point is missing.")
        print(f"Checked {check_links()} internal Markdown links.", flush=True)
        if args.install:
            print(f"Verified all {check_install()} files in a fresh Codex installation.")
        if args.sync_codex:
            print(sync_codex(args.codex_skills_dir))
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        print(f"Package check failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
