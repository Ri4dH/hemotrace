"""Builds the throwaway projects used by tests/e2e/run.sh.

Usage: python3 -I fixtures.py <command> <args...>
"""

import base64
import hashlib
import os
import signal
import subprocess
import sys
import time
import zipfile


def write(path, text):
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "w") as out:
        out.write(text)


def shop(root):
    """Twenty small functions over five files, one test for one of them."""
    for f in range(5):
        body = "".join(
            "def step_%d_%d(x):\n    return x + %d\n\n\n" % (f, i, i) for i in range(4)
        )
        write(os.path.join(root, "part%d.py" % f), body)
    write(
        os.path.join(root, "test_shop.py"),
        "import unittest, part3\n\n\n"
        "class Shop(unittest.TestCase):\n"
        "    def test_step(self):\n"
        "        self.assertEqual(part3.step_3_2(10), 12)\n",
    )


def edit_shop(root):
    """Edits all twenty functions; only step_3_2 changes what it returns."""
    for f in range(5):
        path = os.path.join(root, "part%d.py" % f)
        with open(path) as src:
            text = src.read()
        for i in range(4):
            old = "return x + %d\n" % i
            new = "return %d + x\n" % i
            if (f, i) == (3, 2):
                new = "return x * 2\n"
            text = text.replace(old, new)
        with open(path, "w") as out:
            out.write(text)


def wheel(folder, name, version, source):
    """A minimal wheel, so package scenarios need no network."""
    info = "%s-%s.dist-info" % (name, version)
    files = {
        "%s/__init__.py" % name: source,
        info + "/METADATA": "Metadata-Version: 2.1\nName: %s\nVersion: %s\n" % (name, version),
        info + "/WHEEL": "Wheel-Version: 1.0\nRoot-Is-Purelib: true\nTag: py3-none-any\n",
    }
    record = ""
    for path, text in files.items():
        digest = base64.urlsafe_b64encode(hashlib.sha256(text.encode()).digest())
        record += "%s,sha256=%s,%d\n" % (path, digest.decode().rstrip("="), len(text.encode()))
    record += info + "/RECORD,,\n"
    files[info + "/RECORD"] = record
    os.makedirs(folder, exist_ok=True)
    target = os.path.join(folder, "%s-%s-py3-none-any.whl" % (name, version))
    with zipfile.ZipFile(target, "w") as out:
        for path, text in files.items():
            out.writestr(path, text)


def wheels(folder):
    for name in ("money", "extra"):
        wheel(folder, name, "1.0", "def total(values, start=0):\n    return sum(values)\n")
        wheel(folder, name, "2.0", "def total(values, start=0):\n    return sum(values) + start\n")


def interrupt(binary, repo, probe):
    """Runs `why`, presses Ctrl+C once a probe is running, prints the exit status."""
    why = subprocess.Popen(
        [binary, "why"], cwd=repo, start_new_session=True,
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    for _ in range(600):
        if subprocess.run(["pgrep", "-f", "^%s$" % probe], stdout=subprocess.DEVNULL).returncode == 0:
            break
        time.sleep(0.1)
    os.killpg(why.pid, signal.SIGINT)
    try:
        code = why.wait(timeout=20)
    except subprocess.TimeoutExpired:
        why.kill()
        code = "hung"
    print("exit %s" % (128 - code if isinstance(code, int) and code < 0 else code))


def exit_word(why):
    try:
        code = why.wait(timeout=30)
    except subprocess.TimeoutExpired:
        why.kill()
        return "hung"
    return 128 - code if code < 0 else code


def interrupt_after(binary, repo, delay):
    """Sends SIGINT to `why` alone, wherever in its search it happens to be."""
    why = subprocess.Popen(
        [binary, "why"], cwd=repo,
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    time.sleep(float(delay))
    why.send_signal(signal.SIGINT)
    print("exit %s" % exit_word(why))


def interrupt_run(binary, repo, script):
    """Presses Ctrl+C during `run`, once the command has made `ready`."""
    run = subprocess.Popen(
        [binary, "run", "--", "sh", script], cwd=repo, start_new_session=True,
    )
    for _ in range(300):
        if os.path.exists(os.path.join(repo, "ready")):
            break
        time.sleep(0.1)
    os.killpg(run.pid, signal.SIGINT)
    print("exit %s" % exit_word(run), flush=True)


if __name__ == "__main__":
    command, args = sys.argv[1], sys.argv[2:]
    actions = {"shop": shop, "edit-shop": edit_shop, "wheels": wheels, "interrupt": interrupt,
               "interrupt-after": interrupt_after, "interrupt-run": interrupt_run, "wheel": wheel}
    actions[command](*args)
