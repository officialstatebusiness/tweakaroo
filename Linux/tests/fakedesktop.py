"""A pretend desktop, so no test ever reads or changes a real setting."""
import json
import os


class Files:
    """A pretend desktop that keeps its settings in a JSON file. Only for tests."""

    def __init__(self, path):
        self.path = path

    def _all(self):
        try:
            with open(self.path, encoding="utf-8") as f:
                return json.load(f)
        except OSError:
            return {}

    def _save(self, d):
        with open(self.path + ".tmp", "w", encoding="utf-8") as f:
            json.dump(d, f)
        os.replace(self.path + ".tmp", self.path)

    def has(self, key):
        return True

    def get(self, key):
        return self._all().get(key)

    def set(self, key, value):
        d = self._all()
        d[key] = value
        self._save(d)

    def reset(self, key):
        d = self._all()
        d.pop(key, None)
        self._save(d)
