#!/usr/bin/env python3
"""Self-test for the --quick engine-lock wait. Uses a temporary HOME and no engine."""
import fcntl
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]
ENGINE = "run_" + "godot.sh"
LOCK = ".eoa_" + "godot.lock"


def executable(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    path.chmod(0o755)


class QuickGateLockWaitTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="eoa-gate-wait-")
        self.base = Path(self.tmp.name)
        self.home = self.base / "home"
        self.home.mkdir()
        self.repo = self.base / "repo"
        tools = self.repo / "tools"
        tools.mkdir(parents=True)
        shutil.copy2(ROOT / "tools/eoa_full_test_gates.sh", tools / "eoa_full_test_gates.sh")
        # Skip the pure-Python suite here; the real shell control flow is retained.
        executable(tools / "map_generation/.venv/bin/python", "#!/bin/sh\nexit 0\n")
        self.marker = self.base / "engine-runs"
        self.engine = tools / ENGINE
        self.set_engine("")
        self.lock_path = self.home / LOCK
        self.env = dict(os.environ)
        self.env.update(
            HOME=str(self.home),
            TMPDIR=str(self.base),
            EOA_GATES_TIMING_JSON=str(self.base / "timing.json"),
            MARKER=str(self.marker),
        )
        self.env.pop("EOA_GATES_LOCK_TIMEOUT", None)
        self.processes = []

    def tearDown(self):
        for p in self.processes:
            if p.poll() is None:
                p.terminate()
            try:
                p.communicate(timeout=5)
            except subprocess.TimeoutExpired:
                p.kill()
                p.communicate()
        self.tmp.cleanup()

    def set_engine(self, extra):
        # Stub engine: verify that the step itself holds the lock.
        executable(
            self.engine,
            "#!/usr/bin/env python3\n"
            "import fcntl, os, time\n"
            "from pathlib import Path\n"
            f"lock = Path(os.environ['HOME']) / {LOCK!r}\n"
            "with open(lock, 'a') as f:\n"
            "    try:\n"
            "        fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)\n"
            "    except BlockingIOError:\n"
            "        pass\n"
            "    else:\n"
            "        raise SystemExit('engine step did not hold its lock')\n"
            "marker = Path(os.environ['MARKER'])\n"
            "first = not marker.exists()\n"
            "with marker.open('a') as f:\n"
            "    f.write('run\\n')\n"
            + extra
            + "import re, sys\n" +
            "for arg in sys.argv[1:]:\n    print(Path(arg).stem + ': RESULT=PASS')\n" +
            "print('HeadlessRttInputLockup1Test: RESULT=PASS')\n",
        )

    def start(self, timeout=None):
        env = dict(self.env)
        if timeout is not None:
            env["EOA_GATES_LOCK_TIMEOUT"] = str(timeout)
        p = subprocess.Popen(
            ["bash", str(self.repo / "tools/eoa_full_test_gates.sh"), "--quick"],
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        )
        self.processes.append(p)
        return p

    def hold(self):
        f = self.lock_path.open("a")
        fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return f

    def contend_after_first_step(self, seconds):
        done = self.base / "holder-done"
        # The child inherits the step's lock descriptor and keeps it briefly
        # after that step exits, creating contention before the next step.
        self.set_engine(
            "if first:\n"
            "    pid = os.fork()\n"
            "    if pid == 0:\n"
            "        os.close(1)\n"
            "        os.close(2)\n"
            f"        time.sleep({seconds})\n"
            f"        Path({str(done)!r}).write_text('done')\n"
            "        os._exit(0)\n"
        )

    def test_waits_then_proceeds_without_deadlock(self):
        f = self.hold()
        try:
            p = self.start()
            time.sleep(2)
            self.assertIsNone(p.poll())
            self.assertFalse(self.marker.exists())
        finally:
            f.close()
        out, _ = p.communicate(timeout=60)
        self.assertEqual(p.returncode, 0, out)
        self.assertRegex(out, r"LOCK quick headless steps waited [1-9][0-9]*s; .* proceeding")
        gate = (ROOT / "tools/eoa_full_test_gates.sh").read_text()
        quick = gate.split('if [[ "$QUICK" -eq 1 ]]; then\n  if ! wait_for_quick_engine_lock', 1)[1]
        quick = quick.split('log "FAILED (quick)"', 1)[0]
        expected = len([l for l in quick.splitlines() if l.lstrip().startswith("run_step ")]) + 1
        self.assertEqual(len(self.marker.read_text().splitlines()), expected, out)

    def test_timeout_fails_busy(self):
        with self.hold():
            p = self.start(timeout=1)
            out, _ = p.communicate(timeout=30)
        self.assertEqual(p.returncode, 1, out)
        self.assertIn("timed out after waiting", out)
        self.assertIn("EOA_GATES_LOCK_TIMEOUT=1s", out)
        self.assertIn("FAIL headless_garrison1 GODOT_BUSY", out)
        self.assertFalse(self.marker.exists())

    def test_unrelated_process_name_is_ignored(self):
        word = "game" + "scope"
        standin = subprocess.Popen(
            ["bash", "-c", "exec -a " + word + " sleep 30"],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        )
        self.processes.append(standin)
        p = self.start(timeout=0)
        out, _ = p.communicate(timeout=60)
        self.assertEqual(p.returncode, 0, out)
        self.assertNotIn("GODOT_BUSY", out)
        self.assertTrue(self.marker.exists())
        self.assertIsNone(standin.poll())

    def test_waits_for_contention_between_steps(self):
        self.contend_after_first_step(2)
        p = self.start(timeout=10)
        out, _ = p.communicate(timeout=60)
        self.assertEqual(p.returncode, 0, out)
        self.assertRegex(out, r"LOCK headless_ai_war1 waited [1-9][0-9]*s; .* proceeding")

    def test_later_timeout_fails_remaining_steps_once(self):
        self.contend_after_first_step(3)
        p = self.start(timeout=0)
        out, _ = p.communicate(timeout=30)
        self.assertEqual(p.returncode, 1, out)
        self.assertEqual(out.count("timed out after waiting"), 1, out)
        self.assertIn("FAIL headless_ai_war1 GODOT_BUSY", out)
        self.assertEqual(len(self.marker.read_text().splitlines()), 1, out)
        done = self.base / "holder-done"
        deadline = time.time() + 5
        while not done.exists() and time.time() < deadline:
            time.sleep(0.1)

    def test_invalid_timeout_fails(self):
        p = self.start(timeout="-1")
        out, _ = p.communicate(timeout=30)
        self.assertEqual(p.returncode, 1, out)
        self.assertIn("invalid EOA_GATES_LOCK_TIMEOUT", out)
        self.assertFalse(self.marker.exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
