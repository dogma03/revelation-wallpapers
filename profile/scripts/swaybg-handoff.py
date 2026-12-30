"""Replace Revelation's swaybg after Mango has mapped its replacement."""
import collections
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import time


def layers():
    reply = subprocess.check_output(["mmsg", "get", "all-layers"], timeout=2)
    counts = collections.Counter()

    def visit(node, output=""):
        if isinstance(node, list):
            for child in node:
                visit(child, output)
        elif isinstance(node, dict):
            output = node.get("monitor") or node.get("output") or output
            if "wallpaper" in node.values():
                counts[str(output)] += 1
            for child in node.values():
                if isinstance(child, (list, dict)):
                    visit(child, output)

    visit(json.loads(reply))
    return counts


def previous_players(previous_image):
    # Match the executable, owner, display and exact command used by pywal/Revelation.
    players = []
    for proc in Path("/proc").glob("[0-9]*"):
        fd = None
        try:
            if proc.stat().st_uid != os.getuid() or (proc / "comm").read_text().strip() != "swaybg":
                continue
            fd = os.pidfd_open(int(proc.name))
            args = (proc / "cmdline").read_bytes().rstrip(b"\0").split(b"\0")
            env = (proc / "environ").read_bytes().split(b"\0")
            if b"KIROSHI_SWAYBG=1" not in env and args[1:] != [b"-m", b"fill", b"-i", os.fsencode(previous_image)]:
                continue
            if os.fsencode("WAYLAND_DISPLAY=" + os.environ["WAYLAND_DISPLAY"]) not in env:
                continue
            players.append(fd)
            fd = None
        except OSError:
            continue
        finally:
            if fd is not None:
                os.close(fd)
    return players


def main():
    image, previous_image = sys.argv[1:]
    old = previous_players(previous_image)
    before = layers()
    # map the new background while the previous one still covers all outputs
    new = subprocess.Popen(["swaybg", "-m", "fill", "-i", image], start_new_session=True,
                           env={**os.environ, "KIROSHI_SWAYBG": "1"},
                           stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        deadline = time.monotonic() + 20
        while time.monotonic() < deadline:
            if new.poll() is not None:
                raise RuntimeError("swaybg завершился при загрузке изображения")
            now = layers()
            if now and all(now[k] >= (v + 1 if k else 2 * v) for k, v in before.items()):
                break
            time.sleep(0.08)
        else:
            raise RuntimeError("Mango не подтвердил появление новых обоев")
    except BaseException:
        if new.poll() is None:
            new.terminate()
        new.wait()
        raise
    for fd in old:
        try:
            signal.pidfd_send_signal(fd, signal.SIGTERM)
        except ProcessLookupError:
            pass
        finally:
            os.close(fd)


if __name__ == "__main__":
    main()
