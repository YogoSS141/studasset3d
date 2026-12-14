"""Request a read-only inspection from an enabled StudAsset3D Blender add-on."""

import argparse
import asyncio
import json
from pathlib import Path
import re
import runpy
import time
from uuid import uuid4


mailbox = runpy.run_path(str(
    Path(__file__).resolve().parent / "blender_addon" / "studasset3d_blender" / "mailbox.py"
))
ROOT = mailbox["ROOT"]
VERSION = mailbox["VERSION"]
SESSION_TTL = mailbox["SESSION_TTL"]
safe_directory = mailbox["safe_directory"]
safe_file = mailbox["safe_file"]
read_json = mailbox["read_json"]
write_json = mailbox["write_json"]
SESSION_NAME = re.compile(r"session-([0-9a-f]{32})")
REPORT_STATUSES = ("PASS", "ISSUE", "REVIEW", "INVALID", "ERROR")


def active_sessions():
    if not safe_directory(ROOT.parent) or not safe_directory(ROOT):
        return []
    sessions = []
    for directory in ROOT.iterdir():
        match = SESSION_NAME.fullmatch(directory.name)
        if not match or not safe_directory(directory):
            continue
        manifest = directory / "session.json"
        try:
            info = read_json(manifest, limit=4096)
            age = time.time() - manifest.lstat().st_mtime
        except (OSError, ValueError):
            continue
        if (age > SESSION_TTL or age < -SESSION_TTL or info.get("version") != VERSION
                or info.get("sessionId") != match[1]):
            continue
        if not all(isinstance(info.get(key), str) and 0 < len(info[key]) <= 512
                   for key in ("fileName", "scene")):
            continue
        sessions.append((directory, info))
    return sessions


def select_session(target):
    sessions = active_sessions()
    if not sessions:
        raise RuntimeError("Open Blender and enable the StudAsset3D Blender add-on, then retry.")
    if target:
        matches = [(directory, info) for directory, info in sessions if any(
            info[key].casefold() == target.casefold() for key in ("sessionId", "fileName")
        )]
    else:
        matches = sessions
    if len(matches) != 1:
        options = ", ".join(f'{info["fileName"]} ({info["sessionId"]})' for _, info in sessions)
        raise RuntimeError(f"Choose one active Blender session by file name or session ID. Available: {options}")
    return matches[0]


async def inspect(*, blender=None, studded=True):
    directory, session = select_session(blender)
    message_id = uuid4().hex
    request = directory / f"request-{message_id}.json"
    response = directory / f"response-{message_id}.json"
    try:
        write_json(request, {"version": VERSION, "action": "inspect_selection", "studded": studded})
        loop = asyncio.get_running_loop()
        deadline = loop.time() + 12
        while loop.time() < deadline:
            if not safe_directory(directory):
                raise RuntimeError("Blender closed the inspection connection. Enable the add-on again and retry.")
            if safe_file(response):
                report = read_json(response, limit=1024 * 1024)
                if report.get("sessionId") != session["sessionId"] or report.get("status") not in REPORT_STATUSES:
                    raise RuntimeError("Blender returned an invalid inspection report.")
                if blender and blender.casefold() == session["fileName"].casefold():
                    if str(report.get("fileName", "")).casefold() != blender.casefold():
                        raise RuntimeError("The active Blender file changed. Select the intended file and run the check again.")
                return report
            await asyncio.sleep(0.1)
        raise RuntimeError("Blender did not answer. Finish any active dialog or operation, then retry.")
    finally:
        if safe_directory(directory):
            request.unlink(missing_ok=True)
            response.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--blender", help="exact Blender file name or connection ID")
    parser.add_argument("--smooth", action="store_true", help="skip stud requirements for an intentional smooth finish")
    args = parser.parse_args()
    try:
        result = asyncio.run(inspect(blender=args.blender, studded=not args.smooth))
    except (OSError, ValueError, RuntimeError) as error:
        result = {"status": "ERROR", "reason": explain_error(error)}
    print(json.dumps(result, ensure_ascii=True, indent=2))
    return int(result["status"] in {"ERROR", "INVALID"})


def explain_error(error):
    if isinstance(error, RuntimeError):
        return str(error)
    return "The local Blender connection could not exchange the report. Re-enable the add-on and retry."


if __name__ == "__main__":
    raise SystemExit(main())
