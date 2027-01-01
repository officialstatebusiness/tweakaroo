#!/usr/bin/env python3
"""Makes build/Tweakaroo-linux.tar.gz. The same source always gives the same file, and it names no user."""
import gzip
import io
import os
import tarfile

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = "tweakaroo-linux"
RUN = {"install.sh", "uninstall.sh", "bin/tweakaroo"}


def files():
    yield "LICENSE", os.path.join(HERE, "..", "LICENSE")
    for name in ("install.sh", "uninstall.sh", "bin/tweakaroo"):
        yield name, os.path.join(HERE, name)
    for folder, ends in (("share", (".desktop", ".svg")), ("tweakaroo", (".py", ".json"))):
        for f in sorted(os.listdir(os.path.join(HERE, folder))):
            if f.endswith(ends):
                yield folder + "/" + f, os.path.join(HERE, folder, f)


def build(out):
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode="w", format=tarfile.USTAR_FORMAT) as tar:
        for name, path in files():
            with open(path, "rb") as f:
                data = f.read()
            info = tarfile.TarInfo(TOP + "/" + name)
            info.size, info.mode = len(data), 0o755 if name in RUN else 0o644
            tar.addfile(info, io.BytesIO(data))
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "wb") as f, gzip.GzipFile(filename="", mode="wb", fileobj=f, mtime=0) as z:
        z.write(raw.getvalue())
    return out


if __name__ == "__main__":
    path = build(os.path.join(HERE, "build", "Tweakaroo-linux.tar.gz"))
    print("%s (%d KB)" % (path, os.path.getsize(path) // 1024))
