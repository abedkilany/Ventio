"""Windows-only infrastructure smoke; executes no product tests."""
import pathlib
import subprocess
import sys
import tempfile
import time

import vito_guarded as guard


def main():
    if sys.platform != "win32":
        raise RuntimeError("Windows runner required")
    flutter = sys.argv[1]
    with tempfile.TemporaryDirectory(prefix="vito smoke ") as tmp:
        root = pathlib.Path(tmp)
        batch = root / "probe script.bat"
        batch.write_text('@echo off\r\nif not "%~1"=="hello world" exit /b 9\r\necho BATCH_OK\r\nexit /b 0\r\n', encoding="ascii")
        log = root / "batch.log"
        code, _ = guard.run([str(batch), "hello world"], log, 20)
        assert code == 0 and b"BATCH_OK" in log.read_bytes(), "Batch quoting failed"

        log = root / "flutter.log"
        code, _ = guard.run([flutter, "--version", "--machine"], log, 90)
        assert code == 0 and b"3.44.1" in log.read_bytes(), "Flutter launch failed"

        log = root / "unicode.log"
        runner = pathlib.Path(guard.__file__)
        result = subprocess.run(
            [sys.executable, "-u", str(runner), "command", "--seconds", "20",
             "--log", str(log), "--", sys.executable, "-c",
             "import sys; sys.stdout.buffer.write(bytes.fromhex('e2889a20d985d8b1d8add8a8d8a7'))"],
            capture_output=True, timeout=30,
        )
        assert result.returncode == 0 and bytes.fromhex("e2889a20d985d8b1d8add8a8d8a7") in result.stdout, "UTF-8 relay failed"

        marker = root / "orphan.txt"
        child = "import pathlib,time; time.sleep(6); pathlib.Path(" + repr(str(marker)) + ").write_text('orphan')"
        parent = "import subprocess,sys,time; subprocess.Popen([sys.executable,'-c'," + repr(child) + "]); print('CHILD_STARTED',flush=True); time.sleep(60)"
        log = root / "timeout.log"
        code, _ = guard.run([sys.executable, "-c", parent], log, 2)
        assert code == 124 and b"CHILD_STARTED" in log.read_bytes(), "Timeout not exercised"
        time.sleep(6)
        assert not marker.exists(), "Timed-out descendant survived"
        log = root / "next.log"
        code, _ = guard.run([sys.executable, "-c", "print('NEXT_OK')"], log, 20)
        assert code == 0 and b"NEXT_OK" in log.read_bytes(), "Next process failed"
    print("PASS: Windows batch, Flutter launch, UTF-8, timeout tree and continuation")


if __name__ == "__main__":
    main()
