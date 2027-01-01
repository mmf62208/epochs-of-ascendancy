#!/usr/bin/env python3
"""Self-test for the --quick engine-lock wait. Uses a temporary HOME and no engine."""
import fcntl
import os
from pathlib import Path
import shutil
import sys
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
        executable(
            tools / "map_generation/.venv/bin/python",
            "#!/bin/sh\n"
            'if [ "$1" = "-" ] && [ "$2" = "eoa-process-scan" ]; then\n'
            f'  exec "{sys.executable}" "$@"\n'
            "fi\nexit 0\n",
        )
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
        self.env.pop("EOA_QUICK_GATE_LOCK_FD", None)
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
            + "import sys\n" +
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

    def install_flock_wrapper(self, mode, seconds=0):
        # Compete immediately after each successful acquisition, or take the
        # lock immediately after the first step releases it.
        bindir = self.base / "tools-bin"
        real = shutil.which("flock")
        code = f"""#!{sys.executable}
import fcntl, os, subprocess, sys, time
from pathlib import Path
args = sys.argv[1:]
rc = subprocess.call([{real!r}] + args, close_fds=False)
base = Path({str(self.base)!r})
lock = Path({str(self.lock_path)!r})
mode = {mode!r}
if rc == 0 and mode == "compete" and args[0] != "-u":
    pid = os.fork()
    if pid == 0:
        # Separate open file description, as another process would use.
        with lock.open("a") as f:
            try:
                fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                result = "blocked"
            else:
                result = "acquired"
                fcntl.flock(f, fcntl.LOCK_UN)
        with (base / "competition").open("a") as f:
            f.write(result + "\\n")
        os._exit(0)
    os.waitpid(pid, 0)
if rc == 0 and mode == "between" and args[0] == "-u" and not (base / "between-started").exists():
    (base / "between-started").write_text("1")
    ready_r, ready_w = os.pipe()
    pid = os.fork()
    if pid == 0:
        os.close(ready_r)
        os.close(1)
        os.close(2)
        # Close the gate's inherited lock descriptor.
        gate_fd = int(args[1])
        try:
            os.close(gate_fd)
        except OSError:
            pass
        with lock.open("a") as f:
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
            os.write(ready_w, b"1")
            os.close(ready_w)
            time.sleep({seconds!r})
        (base / "holder-done").write_text("done")
        os._exit(0)
    (base / "holder-pid").write_text(str(pid))
    os.close(ready_w)
    os.read(ready_r, 1)
    os.close(ready_r)
sys.exit(rc)
"""
        executable(bindir / "flock", code)
        self.env["PATH"] = str(bindir) + os.pathsep + self.env.get("PATH", "")

    def contend_after_first_step(self, seconds):
        self.install_flock_wrapper("between", seconds)

    def standin(self, name, *args, folder="standins"):
        path = self.base / folder / name
        path.parent.mkdir(parents=True, exist_ok=True)
        if not path.exists():
            shutil.copy2(shutil.which("sleep"), path)
        p = subprocess.Popen(
            [str(path), *args],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        self.processes.append(p)
        time.sleep(0.1)
        self.assertIsNone(p.poll())
        return p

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
        self.assertRegex(out, r"LOCK headless_garrison1 waited [1-9][0-9]*s; holding .* proceeding")
        gate = (ROOT / "tools/eoa_full_test_gates.sh").read_text()
        quick = '\n    run_step headless_garrison1 env' + gate.split('\n    run_step headless_garrison1 env', 1)[1]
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
        engine_word = "go" + "dot"
        display_word = "game" + "scope"
        standin = self.standin(
            "harmless-waiter", "30",
            folder=engine_word + "-" + display_word + "-tmp",
        )
        args_standin = subprocess.Popen(
            [sys.executable, "-c", "import time; time.sleep(30)", engine_word, display_word],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        self.processes.append(args_standin)
        helper = self.standin(engine_word + "-waiter", "30")
        # Exact exported-name prefix is still a different executable name.
        prefix = self.standin("EpochsOfAscendancy.x86_64-helper", "30")
        p = self.start(timeout=0)
        out, _ = p.communicate(timeout=60)
        self.assertEqual(p.returncode, 0, out)
        self.assertNotIn("GODOT_BUSY", out)
        self.assertTrue(self.marker.exists())
        for s in (standin, args_standin, helper, prefix):
            self.assertIsNone(s.poll())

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


    def test_competitor_cannot_enter_after_acquisition(self):
        self.install_flock_wrapper("compete")
        f = self.hold()
        try:
            p = self.start(timeout=10)
            time.sleep(1)
            self.assertFalse(self.marker.exists())
        finally:
            f.close()
        out, _ = p.communicate(timeout=60)
        self.assertEqual(p.returncode, 0, out)
        results = (self.base / "competition").read_text().splitlines()
        steps = len([l for l in out.splitlines() if l.startswith("[eoa-gates] OK   headless_")])
        self.assertGreater(steps, 0)
        self.assertEqual(len(results), steps, out)
        self.assertEqual(set(results), {"blocked"}, out)
        # Every step released its lock at completion.
        with self.hold():
            pass

    def test_exact_name_lockless_engine_times_out(self):
        standin = self.standin("EpochsOfAscendancy.x86_64", "30")
        p = self.start(timeout=1)
        out, _ = p.communicate(timeout=30)
        self.assertEqual(p.returncode, 1, out)
        self.assertIn("waiting for engine process", out)
        self.assertIn(str(standin.pid) + ":EpochsOfAscendancy.x86_64", out)
        self.assertIn("timed out after waiting", out)
        self.assertIn("FAIL headless_garrison1 GODOT_BUSY", out)
        self.assertNotIn("LOCK_TOOL_ERROR", out)
        self.assertFalse(self.marker.exists())

    def test_exact_name_lockless_engine_exit_allows_progress(self):
        standin = self.standin("go" + "dot", "2")
        p = self.start(timeout=10)
        out, _ = p.communicate(timeout=60)
        self.assertEqual(p.returncode, 0, out)
        self.assertIn("waiting for engine process", out)
        self.assertRegex(out, r"LOCK headless_garrison1 waited [1-9][0-9]*s; holding .* proceeding")
        self.assertTrue(self.marker.exists())
        standin.wait(timeout=5)

    def test_symlinked_engine_argv0_is_detected(self):
        path = self.base / ("Go" + "dot")
        path.symlink_to(shutil.which("sleep"))
        p0 = subprocess.Popen([str(path), "30"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.processes.append(p0)
        time.sleep(0.1)
        p = self.start(timeout=0)
        out, _ = p.communicate(timeout=30)
        self.assertEqual(p.returncode, 1, out)
        self.assertIn(str(p0.pid) + ":" + path.name, out)
        self.assertFalse(self.marker.exists())

    def test_gate_ignores_its_own_child_engine(self):
        # Call the scanner from a shell that owns a stand-in child, then from
        # a separate shell that does not.
        path = self.base / "EpochsOfAscendancy"
        shutil.copy2(shutil.which("sleep"), path)
        gate = (ROOT / "tools/eoa_full_test_gates.sh").read_text()
        scan = gate.split("quick_external_engines() {", 1)[1].split("\nquick_lock_fail()", 1)[0]
        script = self.base / "scan.sh"
        # The outer test process itself is not the scanner's shell.
        script.write_text(
            "quick_external_engines() {" + scan + "\n"
            '"$1" 30 &\n'
            "child=$!\n"
            "sleep 0.1\n"
            "quick_external_engines > \"$2/owned\"\n"
            'bash "$3/other.sh" > "$2/other"\n'
            'echo "$child" > "$2/child"\n'
            'kill "$child"\nwait "$child" 2>/dev/null || true\n'
        )
        (self.base / "other.sh").write_text("quick_external_engines() {" + scan + "\nquick_external_engines\n")
        env = dict(self.env, PYTHON=sys.executable)
        subprocess.run(["bash", str(script), str(path), str(self.base), str(self.base)], env=env, check=True, timeout=30)
        child = (self.base / "child").read_text().strip()
        token = child + ":EpochsOfAscendancy"
        self.assertNotIn(token, (self.base / "owned").read_text().split())
        self.assertIn(token, (self.base / "other").read_text().split())

    def assert_tool_error(self, p):
        out, _ = p.communicate(timeout=60)
        self.assertEqual(p.returncode, 1, out)
        self.assertIn("LOCK_TOOL_ERROR", out)
        self.assertNotIn("GODOT_BUSY", out)
        self.assertIn("FAILED (quick)", out)
        self.assertNotIn("ALL PASSED", out)
        self.assertFalse(self.marker.exists())
        return out

    def test_broken_flock_reports_distinct_error(self):
        bindir = self.base / "broken-bin"
        executable(bindir / "flock", "#!/bin/sh\necho 'simulated flock failure' >&2\nexit 65\n")
        self.env["PATH"] = str(bindir) + os.pathsep + self.env.get("PATH", "")
        out = self.assert_tool_error(self.start(timeout=1))
        self.assertIn("flock failed", out)
        self.assertIn("exit 65", out)

    def test_missing_flock_reports_distinct_error(self):
        bindir = self.base / "missing-bin"
        bindir.mkdir()
        for directory in self.env.get("PATH", "").split(os.pathsep):
            if not directory or not os.path.isdir(directory):
                continue
            for entry in os.scandir(directory):
                target = bindir / entry.name
                if entry.name == "flock" or target.exists() or target.is_symlink():
                    continue
                if entry.is_file() and os.access(entry.path, os.X_OK):
                    target.symlink_to(os.path.abspath(entry.path))
        self.env["PATH"] = str(bindir)
        out = self.assert_tool_error(self.start(timeout=1))
        self.assertIn("flock command not found", out)

if __name__ == "__main__":
    unittest.main(verbosity=2)
