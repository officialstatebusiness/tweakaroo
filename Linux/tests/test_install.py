"""Installing and removing, in a throwaway home folder with a pretend Python, so the app itself never starts."""
import os
import shutil
import subprocess
import tarfile
import tempfile
import unittest

import importlib.util

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("package", os.path.join(HERE, "..", "package.py"))
package = importlib.util.module_from_spec(spec)
spec.loader.exec_module(package)
ID = "local.tweakaroo.Tweakaroo"


class Install(unittest.TestCase):
    def setUp(self):
        self.dir = os.path.realpath(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.dir)
        self.home = self.dir + "/my $home"
        os.mkdir(self.home)
        with tarfile.open(package.build(self.dir + "/p/t.tar.gz")) as t:
            self.assertEqual({(m.uname, m.uid, m.mtime) for m in t.getmembers()}, {("", 0, 0)})
            for m in t.getmembers():
                self.assertTrue(m.isfile() and m.name.startswith("tweakaroo-linux/") and ".." not in m.name)
            t.extractall(self.dir)
        self.src = self.dir + "/tweakaroo-linux"
        self.python = self.dir + "/python"
        self.answer(0)
        self.env = {"HOME": self.home, "PATH": "/usr/bin:/bin", "TWEAKAROO_PYTHON": self.python}

    def answer(self, code):
        with open(self.python, "w") as f:
            f.write('#!/bin/sh\necho "$PYTHONPATH|$*" >> "%s/calls"\nexit %d\n' % (self.dir, code))
        os.chmod(self.python, 0o755)

    def run_it(self, *args):
        p = subprocess.run(args, env=self.env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True, timeout=30)
        return p.returncode, p.stdout

    def here(self, *path):
        return os.path.join(self.home, *path)

    def tree(self):
        return sorted(os.path.relpath(os.path.join(d, f), self.home) for d, _, fs in os.walk(self.home) for f in fs)

    def test_same_package_twice(self):
        with open(package.build(self.dir + "/a.tar.gz"), "rb") as a, open(package.build(self.dir + "/b.tar.gz"), "rb") as b:
            self.assertEqual(a.read(), b.read())

    def test_install_twice_and_remove(self):
        for _ in range(2):
            code, out = self.run_it(self.src + "/install.sh")
            self.assertEqual(code, 0, out)
        with open(self.here(".local/share/applications", ID + ".desktop")) as f:
            entry = f.read()
        self.assertNotIn("@COMMAND@", entry)
        self.assertIn('Exec="%s/.local/lib/tweakaroo/bin/tweakaroo" --restore\n' % self.home.replace("$", "\\\\$"), entry)
        self.assertEqual(self.run_it(self.here(".local/bin/tweakaroo"), "--check")[0], 0)
        with open(self.dir + "/calls") as f:
            last = f.read().split("\n")[-2]
        self.assertEqual(os.path.realpath(last.split("|")[0]), self.here(".local/lib/tweakaroo"))
        self.assertTrue(last.endswith("|-m tweakaroo --check"))
        code, out = self.run_it(self.here(".local/lib/tweakaroo/uninstall.sh"), "--purge")
        self.assertEqual(code, 0, out)
        self.assertEqual(self.tree(), [])
        self.assertFalse(os.path.lexists(self.here(".local/bin/tweakaroo")))

    def test_not_removed_until_settings_are_back(self):
        self.run_it(self.src + "/install.sh")
        os.makedirs(self.here(".config/tweakaroo"))
        record = self.here(".config/tweakaroo/restore.json")
        with open(record, "w") as f:
            f.write("{}")
        self.answer(1)
        un = self.here(".local/lib/tweakaroo/uninstall.sh")
        code, out = self.run_it(un, "--purge")
        self.assertEqual(code, 1, out)
        self.assertTrue(os.path.exists(un))
        self.assertEqual(self.run_it(un, "--force", "--purge")[0], 0)
        self.assertEqual(self.tree(), [".config/tweakaroo/restore.json"])

    def test_leaves_another_program_alone(self):
        os.makedirs(self.here(".local/bin"))
        with open(self.here(".local/bin/tweakaroo"), "w") as f:
            f.write("someone else's")
        self.assertEqual(self.run_it(self.src + "/install.sh")[0], 1)
        self.assertEqual(self.tree(), [".local/bin/tweakaroo"])


if __name__ == "__main__":
    unittest.main()
