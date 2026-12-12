#!/usr/bin/env python3
"""Run the inline-editing smoke fixture in real GUI and terminal Emacs."""

import argparse
import fcntl
import os
from pathlib import Path
import pty
import select
import shlex
import signal
import subprocess
import tempfile
import termios
import time


def run_terminal(command, env):
    master, slave = pty.openpty()

    def set_terminal():
        os.setsid()
        fcntl.ioctl(slave, termios.TIOCSCTTY, 0)

    process = subprocess.Popen(
        command,
        stdin=slave,
        stdout=slave,
        stderr=slave,
        env=dict(env, TERM="xterm-256color"),
        preexec_fn=set_terminal,
    )
    os.close(slave)
    try:
        deadline = time.monotonic() + 30
        while process.poll() is None:
            if time.monotonic() >= deadline:
                raise TimeoutError("terminal Emacs did not finish within 30 seconds")
            if select.select([master], [], [], 0.1)[0]:
                try:
                    os.read(master, 65536)
                except OSError:
                    break
        return process.wait(timeout=5)
    finally:
        if process.poll() is None:
            os.killpg(process.pid, signal.SIGTERM)
            process.wait(timeout=5)
        os.close(master)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--emacs", default="emacs")
    parser.add_argument("--terminal-only", action="store_true")
    parser.add_argument("--screenshot", help="optional GUI screenshot (requires import)")
    args = parser.parse_args()
    root = Path(__file__).resolve().parent.parent
    command = shlex.split(args.emacs) + [
        "-Q", "-L", str(root), "-l",
        str(root / "test/org-table-wrap-inline-interactive.el"),
    ]
    with tempfile.TemporaryDirectory(prefix="org-table-wrap-inline-") as scratch:
        cases = ["terminal"] if args.terminal_only else ["GUI", "terminal"]
        for case in cases:
            result = Path(scratch) / f"{case}.txt"
            env = dict(os.environ, OTW_INLINE_RESULT=str(result))
            env.pop("OTW_INLINE_SCREENSHOT", None)
            if case == "GUI":
                if args.screenshot:
                    env["OTW_INLINE_SCREENSHOT"] = str(Path(args.screenshot).resolve())
                code = subprocess.run(
                    ["xvfb-run", "-a"] + command,
                    env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                    timeout=30, check=False,
                ).returncode
            else:
                code = run_terminal(command[:1] + ["-nw"] + command[1:], env)
            output = result.read_text() if result.exists() else "No result file produced.\n"
            print(output, end="")
            if code != 0 or not output.startswith("PASS:"):
                raise SystemExit(f"{case} inline editing checks failed (exit {code})")


if __name__ == "__main__":
    main()
