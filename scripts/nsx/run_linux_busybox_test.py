#!/usr/bin/env python3
import argparse
import os
import re
import select
import signal
import subprocess
import sys
import time

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
RV32X_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, "..", ".."))
SIM_DIR = os.path.join(RV32X_DIR, "simulation")
DEFAULT_ELF = os.path.join(
    RV32X_DIR,
    "software",
    "opensbi",
    "build",
    "platform",
    "rv32xsoc",
    "firmware",
    "fw_payload.elf",
)
DEFAULT_LOG = "/tmp/linux_build/boot.log"

CMD_TIMEOUT_S = 60.0
VERILATOR_WARN_RE = re.compile(r"\[\d+\] %Warning:[^\n]*\n")
PARTIAL_WARN_RE = re.compile(
    r"\[\d+\](?: %(?:W(?:a(?:r(?:n(?:i(?:n(?:g(?::[^\n]*)?)?)?)?)?)?)?)?)?$"
)
COMMANDS = [
    "uname -a\n",
    "cat /proc/cpuinfo\n",
    "ls -la /\n",
    "busybox | head -n 4\n",
    'echo "NSXC_LINUX_BUSYBOX_OK=$((6*7))"\n',
]


def drain_ready(fds, buf, pending_by_fd, log_fp, milestones_seen):
    rlist, _, _ = select.select(fds, [], [], 0.2)
    for fd in rlist:
        try:
            chunk = os.read(fd, 4096)
        except OSError:
            chunk = b""
        if not chunk:
            rem = pending_by_fd.pop(fd, "")
            if rem:
                buf.append(rem)
            if fd in fds:
                fds.remove(fd)
            continue
        text = chunk.decode("utf-8", errors="replace")
        log_fp.write(text)
        log_fp.flush()
        data = pending_by_fd.get(fd, "") + text
        data = VERILATOR_WARN_RE.sub("", data)
        m = PARTIAL_WARN_RE.search(data)
        if m:
            clean = data[:m.start()]
            pending_by_fd[fd] = data[m.start():]
        else:
            clean = data
            pending_by_fd[fd] = ""
        if not clean:
            continue
        buf.append(clean)
        joined = "".join(buf)
        for tag, msg in [
            ("OpenSBI", "[milestone] OpenSBI banner observed"),
            ("Linux version", "[milestone] Linux kernel banner observed"),
            ("=== RV32X NSXC LINUX BOOTED ===", "[milestone] /etc/init.d/rcS banner observed"),
            ("Please press Enter to activate this console.", "[milestone] Console prompt observed"),
        ]:
            if tag not in milestones_seen and tag in joined:
                milestones_seen.add(tag)
                print(msg, flush=True)


def send_slow(stdin_fd, text, fds, buf, pending_by_fd, log_fp, milestones_seen):
    for ch in text.encode("utf-8"):
        before_len = sum(len(x) for x in buf)
        os.write(stdin_fd, bytes([ch]))
        target = "\n" if ch in (10, 13) else chr(ch)
        t0 = time.monotonic()
        while time.monotonic() - t0 < 1.5:
            drain_ready(fds, buf, pending_by_fd, log_fp, milestones_seen)
            delta = "".join(buf)[before_len:]
            if target in delta or ("\r" in delta and ch in (10, 13)):
                break
        else:
            if time.monotonic() - t0 < 0.08:
                time.sleep(0.08)


def check_fatal(full_text):
    for needle in [
        "Kernel panic",
        "Instruction Memory violation",
        "Data memory violation",
    ]:
        if needle in full_text:
            return needle
    return None


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--elf", default=DEFAULT_ELF)
    parser.add_argument("--log", default=DEFAULT_LOG)
    parser.add_argument("--timeout", type=float, default=420.0)
    args = parser.parse_args()

    os.makedirs(os.path.dirname(os.path.abspath(args.log)), exist_ok=True)
    proc = subprocess.Popen(
        ["./rv32x_simulation", os.path.abspath(args.elf), "--no-sim-exit"],
        cwd=SIM_DIR,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        bufsize=0,
    )
    assert proc.stdin is not None and proc.stdout is not None and proc.stderr is not None
    stdin_fd = proc.stdin.fileno()
    fds = [proc.stdout.fileno(), proc.stderr.fileno()]

    buf = []
    pending_by_fd = {}
    milestones_seen = set()
    start_t = time.monotonic()

    try:
        with open(args.log, "w", encoding="utf-8", errors="replace") as log_fp:
            while True:
                drain_ready(fds, buf, pending_by_fd, log_fp, milestones_seen)
                full_text = "".join(buf)
                fatal = check_fatal(full_text)
                if fatal:
                    print(f"[ERROR] Fatal output detected: {fatal}", file=sys.stderr, flush=True)
                    return 2
                if (
                    "=== RV32X NSXC LINUX BOOTED ===" in full_text
                    and (
                        "Please press Enter to activate this console." in full_text
                        or "\n/ # " in full_text
                        or full_text.endswith("# ")
                    )
                ):
                    break
                if proc.poll() is not None:
                    drain_ready(fds, buf, pending_by_fd, log_fp, milestones_seen)
                    print(f"[ERROR] Simulator exited early with code {proc.returncode}", file=sys.stderr, flush=True)
                    return 3
                if time.monotonic() - start_t > args.timeout:
                    print(f"[ERROR] Timed out waiting for BusyBox console after {args.timeout}s", file=sys.stderr, flush=True)
                    return 4

            print(f"[info] Reached BusyBox userland in {time.monotonic() - start_t:.1f}s", flush=True)

            full_text = "".join(buf)
            if "\n/ # " not in full_text and not full_text.endswith("# "):
                send_slow(stdin_fd, "\n", fds, buf, pending_by_fd, log_fp, milestones_seen)
                cmd_t = time.monotonic()
                while True:
                    drain_ready(fds, buf, pending_by_fd, log_fp, milestones_seen)
                    tail = "".join(buf)[len(full_text):]
                    if "# " in tail:
                        break
                    if proc.poll() is not None or time.monotonic() - cmd_t > CMD_TIMEOUT_S:
                        print("[ERROR] Timed out waiting for initial shell prompt '# '", file=sys.stderr, flush=True)
                        return 5

            for cmd in COMMANDS:
                cursor = len("".join(buf))
                print(f"[cmd] {cmd.strip()}", flush=True)
                send_slow(stdin_fd, cmd, fds, buf, pending_by_fd, log_fp, milestones_seen)
                cmd_t = time.monotonic()
                while True:
                    drain_ready(fds, buf, pending_by_fd, log_fp, milestones_seen)
                    full_text = "".join(buf)
                    fatal = check_fatal(full_text)
                    if fatal:
                        print(f"[ERROR] Fatal output during '{cmd.strip()}': {fatal}", file=sys.stderr, flush=True)
                        return 6
                    tail = full_text[cursor:]
                    if cmd.startswith("echo ") and "NSXC_LINUX_BUSYBOX_OK=42" in tail and "# " in tail[tail.index("NSXC_LINUX_BUSYBOX_OK=42"):]:
                        break
                    elif not cmd.startswith("echo ") and ("\n# " in tail or "/ # " in tail or tail.endswith("# ")):
                        lines = tail.splitlines()
                        if len(lines) >= 2 and tail.rstrip(" ").endswith("#") or "\n/ # " in tail or "\n# " in tail:
                            break
                    if proc.poll() is not None:
                        print(f"[ERROR] Simulator exited unexpectedly ({proc.returncode})", file=sys.stderr, flush=True)
                        return 7
                    if time.monotonic() - cmd_t > CMD_TIMEOUT_S:
                        print(f"[ERROR] Timed out waiting for prompt after '{cmd.strip()}'", file=sys.stderr, flush=True)
                        return 8

            if "NSXC_LINUX_BUSYBOX_OK=42" not in "".join(buf):
                print("[ERROR] NSXC_LINUX_BUSYBOX_OK=42 not found in UART output", file=sys.stderr, flush=True)
                return 9

            print("[SUCCESS] Verified Linux + BusyBox interactive UART shell (NSXC_LINUX_BUSYBOX_OK=42)", flush=True)
            return 0
    finally:
        if proc.poll() is None:
            proc.send_signal(signal.SIGINT)
            try:
                proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                proc.terminate()
                try:
                    proc.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()


if __name__ == "__main__":
    sys.exit(main())
