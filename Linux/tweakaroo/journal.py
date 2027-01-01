"""The record that makes "Restore everything" trustworthy.

Before any desktop setting is changed, its value is written to restore.json and flushed to the disk.
Only then is the setting changed. So whatever happens next (a crash, a power cut, a killed program),
the value you had is on record, and Restore puts it back.

One entry per setting:
    before  the value you had, or null if you had never set it (then Restore resets it)
    wrote   values Tweakaroo has put there, so a change YOU make later is recognised as yours
"""
import json
import os
import shutil

from .store import write_atomic


class SettingError(Exception):
    """A setting could not be read or changed. The text is shown to the person."""


class RecordError(SettingError):
    """The record could not be written or read, so nothing may be changed."""


def original(backend, now, before, wrote):
    """What the setting is without Tweakaroo: the recorded value while ours is showing, and whatever is
    there now if you have changed it yourself since. A backend whose value has parts (one wallpaper per
    screen) decides this part by part."""
    own = getattr(backend, "original", None)
    if own:
        return own(now, before, wrote)
    return before if now in wrote else now


class Journal:
    def __init__(self, path, backends):
        """backends: name -> object with get(key), set(key, value) and reset(key). Values are strings."""
        self.path, self.backends = path, backends

    # A setting's id is "backend|key".
    def _split(self, sid):
        name, _, key = sid.partition("|")
        if name not in self.backends:
            raise SettingError("%s is not available in this session" % name)
        return self.backends[name], key

    def entries(self):
        try:
            with open(self.path, encoding="utf-8") as f:
                data = json.load(f)
        except FileNotFoundError:
            return {}
        except OSError as e:
            raise RecordError("The restore record could not be read: %s" % e.strerror)
        except ValueError:
            data = None
        good = isinstance(data, dict) and all(
            isinstance(e, dict) and "before" in e and isinstance(e.get("wrote"), list) for e in data.values())
        if not good:
            raise RecordError("The restore record is damaged, so nothing will be changed. It is the file %s" % self.path)
        return data

    def _write(self, data):
        try:
            if data:
                write_atomic(self.path, json.dumps(data, indent=1, ensure_ascii=False))
            elif os.path.exists(self.path):
                os.unlink(self.path)
        except OSError as e:
            raise RecordError("The restore record could not be written: %s" % e.strerror)

    def change(self, sid, value):
        """Records what is there now, then sets the new value."""
        backend, key = self._split(sid)
        data = self.entries()
        now = backend.get(key)
        entry = data.get(sid)
        wrote = entry["wrote"] if entry else []
        before = original(backend, now, entry["before"], wrote) if entry else now
        if before == value:
            # It is already the value you have yourself: put it there if needed, and there is nothing to undo.
            if now != value:
                backend.set(key, value)
            if data.pop(sid, None):
                self._write(data)
            return
        # Ten is plenty: only a crash between the record and the change makes more than one matter.
        data[sid] = {"before": before, "wrote": ([w for w in wrote if w != value] + [value])[-10:]}
        self._write(data)
        backend.set(key, value)

    def restore(self, wanted=lambda sid: True):
        """Puts every recorded value back, except one you have changed yourself since. Each setting is tried even if another fails.
        Returns (how many were put back, [reasons for those that were not]); failures stay on record."""
        data, done, problems = self.entries(), 0, []
        for sid in [s for s in data if wanted(s)]:
            try:
                backend, key = self._split(sid)
                now = backend.get(key)
                want = original(backend, now, data[sid]["before"], data[sid]["wrote"])
                if now != want:
                    if want is None:
                        backend.reset(key)
                    else:
                        backend.set(key, want)
                    if backend.get(key) != want:
                        raise SettingError("%s did not take its old value" % key)
            except SettingError as e:
                problems.append(str(e))
                continue
            del data[sid]
            self._write(data)
            done += 1
        return done, problems

    def set_aside_damaged(self):
        """Moves a damaged record out of the way (kept beside it), so the app can be used again."""
        shutil.move(self.path, self.path + ".damaged")
