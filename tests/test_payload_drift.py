"""Unit tests for scripts/check-payload-drift.py (run: python3 -m unittest discover -s tests)."""
import importlib.util
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "scripts" / "check-payload-drift.py"


def load_module(root: Path):
    spec = importlib.util.spec_from_file_location("payload_drift", SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    mod.ROOT = root
    mod.MAP_PATH = root / "scripts" / "payload-map.json"
    return mod


def write(path: Path, text: str):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


class Fixture(unittest.TestCase):
    def setUp(self):
        self._td = tempfile.TemporaryDirectory()
        self.addCleanup(self._td.cleanup)
        self.root = Path(self._td.name) / "overlay"
        self.alarm = Path(self._td.name) / "alarm"
        for d in (self.root, self.alarm):
            d.mkdir()
        # overlay package + upstream package, initially in sync
        pkg = self.root / "sys-apps" / "foo"
        write(pkg / "foo-1.ebuild", "EAPI=8\n")
        write(pkg / "files" / "a.conf", "A\n")
        write(pkg / "files" / "b.sh", "B-gentoo\n")            # deliberate deviation
        write(pkg / "files" / "pw.patch", "p\n")
        up = self.alarm / "packages" / "foo"
        write(up / "PKGBUILD", "x\n")
        write(up / "a.conf", "A\n")
        write(up / "b.sh", "B-arch\n")
        write(up / "pw.patch", "p\n")
        write(up / "foo.install", "arch only\n")
        # patch set
        write(self.root / "patches" / "portage" / "media-video" / "pw" / "1.patch", "one\n")
        write(self.alarm / "packages" / "pw" / "1.patch", "one\n")
        write(self.root / "scripts" / "payload-map.json", json.dumps(
            {"train_components": [], "train_packages": ["sys-apps/foo"], "packages": {"sys-apps/foo": {"alarm": "foo"}},
             "patch_sets": {"media-video/pw": {"alarm": "pw"}}}))
        self.m = load_module(self.root)
        # record the reviewed state
        mp = self.m.load_map()
        for e in self.m.entries(mp, self.alarm):
            self.m.adopt(e)
        self.m.save_map(mp)

    def run_check(self, *extra):
        argv = ["--alarm", str(self.alarm), *extra]
        import sys
        old = sys.argv
        sys.argv = ["x", *argv]
        try:
            return self.m.main()
        finally:
            sys.argv = old

    def analyse_all(self):
        mp = self.m.load_map()
        return {e.key: self.m.analyse(e) for e in self.m.entries(mp, self.alarm)}


class PayloadDrift(Fixture):
    def test_baseline_is_clean(self):
        mp = self.m.load_map()
        self.assertEqual(mp["packages"]["sys-apps/foo"]["ported"]["b.sh"],
                         self.m.sha256(b"B-arch\n"))
        self.assertEqual(mp["packages"]["sys-apps/foo"]["upstream_only"], ["foo.install"])
        self.assertEqual(self.run_check("--strict"), 0)

    def test_stale_identical_copy_is_fixed_and_revbumped(self):
        write(self.alarm / "packages" / "foo" / "a.conf", "A2\n")
        r = self.analyse_all()["sys-apps/foo"]
        self.assertEqual([f[0] for f in r["fix"]], ["a.conf"])
        self.assertEqual(self.run_check("--strict"), 1)
        self.assertEqual(self.run_check("--fix", "--strict"), 0)
        self.assertEqual((self.root / "sys-apps/foo/files/a.conf").read_text(), "A2\n")
        self.assertTrue((self.root / "sys-apps/foo/foo-1-r1.ebuild").exists())
        self.assertFalse((self.root / "sys-apps/foo/foo-1.ebuild").exists())
        # a second fix bumps again, from -r1 to -r2
        write(self.alarm / "packages" / "foo" / "a.conf", "A3\n")
        self.run_check("--fix")
        self.assertTrue((self.root / "sys-apps/foo/foo-1-r2.ebuild").exists())

    def test_deliberate_deviation_is_only_reported_when_upstream_moves_again(self):
        self.assertEqual(self.analyse_all()["sys-apps/foo"]["report"], [])
        write(self.alarm / "packages" / "foo" / "b.sh", "B-arch-2\n")
        r = self.analyse_all()["sys-apps/foo"]
        self.assertEqual([x[0] for x in r["report"]], ["b.sh"])
        # --fix never touches a ported file
        self.run_check("--fix")
        self.assertEqual((self.root / "sys-apps/foo/files/b.sh").read_text(), "B-gentoo\n")
        self.assertEqual(self.run_check("--strict"), 1)
        # after re-porting by hand, --adopt records the new upstream state
        self.assertEqual(self.run_check("--adopt", "sys-apps/foo"), 0)
        self.assertEqual(self.run_check("--strict"), 0)

    def test_new_upstream_file_is_reported_not_copied(self):
        write(self.alarm / "packages" / "foo" / "new.rules", "R\n")
        r = self.analyse_all()["sys-apps/foo"]
        self.assertEqual(r["new"], ["new.rules"])
        self.run_check("--fix")
        self.assertFalse((self.root / "sys-apps/foo/files/new.rules").exists())
        self.assertEqual(self.run_check("--strict-train"), 1)  # foo is a train package
        self.assertEqual(self.run_check("--strict"), 1)

    def test_patch_set_is_copied_without_revbump(self):
        write(self.alarm / "packages" / "pw" / "1.patch", "one-v2\n")
        write(self.alarm / "packages" / "pw" / "2.patch", "two\n")
        r = self.analyse_all()["media-video/pw"]
        self.assertEqual([f[0] for f in r["fix"]], ["1.patch"])
        self.assertEqual(r["new"], ["2.patch"])
        self.run_check("--fix")
        self.assertEqual((self.root / "patches/portage/media-video/pw/1.patch").read_text(), "one-v2\n")

    def test_no_revbump_when_ebuild_already_changed_in_the_worktree(self):
        subprocess.run(["git", "init", "-q"], cwd=self.root, check=True)
        subprocess.run(["git", "add", "-A"], cwd=self.root, check=True)
        subprocess.run(["git", "-c", "user.email=t@e", "-c", "user.name=t", "commit", "-qm", "base"],
                       cwd=self.root, check=True)
        # a pin bump in the same run renamed the ebuild to a new version
        subprocess.run(["git", "mv", "sys-apps/foo/foo-1.ebuild", "sys-apps/foo/foo-2.ebuild"],
                       cwd=self.root, check=True)
        write(self.alarm / "packages" / "foo" / "a.conf", "A2\n")
        self.run_check("--fix")
        self.assertTrue((self.root / "sys-apps/foo/foo-2.ebuild").exists())
        self.assertFalse((self.root / "sys-apps/foo/foo-2-r1.ebuild").exists())
        self.assertEqual((self.root / "sys-apps/foo/files/a.conf").read_text(), "A2\n")

    def test_removed_upstream_package_is_reported(self):
        import shutil
        shutil.rmtree(self.alarm / "packages" / "foo")
        r = self.analyse_all()["sys-apps/foo"]
        self.assertTrue(r["missing_upstream"])
        self.assertEqual(self.run_check("--strict"), 1)

    def test_kernel_module_source_transform(self):
        up = ("diff --git a/kernel-open/x.c b/kernel-open/x.c\n--- a/kernel-open/x.c\n+++ b/kernel-open/x.c\n"
              "@@ -1 +1 @@\n-a\n+b\n")
        want = up.replace("a/kernel-open", "a/kernel-module-source/kernel-open").replace(
            "b/kernel-open", "b/kernel-module-source/kernel-open")
        self.assertEqual(self.m.transform_kms(up.encode()).decode(), want)
        # an overlay copy that already carries the prefix counts as in sync
        write(self.alarm / "packages" / "nv" / "0001.patch", up)
        write(self.root / "patches/portage/x11-drivers/nv-1/0001.patch", want)
        mp = self.m.load_map()
        mp["patch_sets"]["x11-drivers/nv-1"] = {"alarm": "nv", "transform": "kernel-module-source"}
        self.m.save_map(mp)
        r = self.analyse_all()["x11-drivers/nv-1"]
        self.assertEqual((r["fix"], r["new"], r["report"]), ([], [], []))
        write(self.alarm / "packages" / "nv" / "0001.patch", up.replace("+b", "+c"))
        r = self.analyse_all()["x11-drivers/nv-1"]
        self.assertEqual([f[0] for f in r["fix"]], ["0001.patch"])
        self.assertIn("kernel-module-source/kernel-open/x.c", r["fix"][0][2].decode())

    def test_rename_mapping(self):
        write(self.root / "sys-apps/foo/files/universal.config", "CONFIG=y\n")
        write(self.alarm / "packages" / "foo" / "config", "CONFIG=y\n")
        mp = self.m.load_map()
        mp["packages"]["sys-apps/foo"]["rename"] = {"universal.config": "config"}
        self.m.save_map(mp)
        self.assertEqual(self.analyse_all()["sys-apps/foo"]["new"], [])
        write(self.alarm / "packages" / "foo" / "config", "CONFIG=m\n")
        self.assertEqual([f[0] for f in self.analyse_all()["sys-apps/foo"]["fix"]], ["universal.config"])


class RealRepo(unittest.TestCase):
    """The committed map must describe the committed tree."""

    ROOT = Path(__file__).resolve().parent.parent

    def test_map_points_at_existing_directories(self):
        m = json.loads((self.ROOT / "scripts" / "payload-map.json").read_text())
        for k in m["packages"]:
            self.assertTrue((self.ROOT / k / "files").is_dir(), k)
        for k in m["patch_sets"]:
            self.assertTrue((self.ROOT / "patches" / "portage" / k).is_dir(), k)
        for k in m["train_packages"]:
            self.assertTrue((self.ROOT / k).is_dir(), k)

    def test_train_components_are_known_sources(self):
        m = json.loads((self.ROOT / "scripts" / "payload-map.json").read_text())
        sources = json.loads((self.ROOT / "scripts" / "sources.json").read_text())
        for c in m["train_components"]:
            self.assertIn(c, sources)

    def test_sync_script_reads_the_train(self):
        spec = importlib.util.spec_from_file_location("sync_upstream", self.ROOT / "scripts" / "sync-upstream.py")
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        train = mod.load_train_components(self.ROOT)
        self.assertEqual(train, set(json.loads((self.ROOT / "scripts" / "payload-map.json").read_text())["train_components"]))
        self.assertTrue({"kernel-aurora", "aura", "uboot-aurora", "aurora-bless", "mesa-aurora"} <= train)

    def test_every_ported_entry_has_a_hash(self):
        m = json.loads((self.ROOT / "scripts" / "payload-map.json").read_text())
        for sect in ("packages", "patch_sets"):
            for k, cfg in m[sect].items():
                for f, h in cfg.get("ported", {}).items():
                    self.assertRegex(h, r"^[0-9a-f]{64}$", f"{k}:{f}")


class VerifyEbuilds(unittest.TestCase):
    """Parsing of PATCHES in scripts/ci/verify-ebuilds.py (the part that decides what is checked)."""

    @classmethod
    def setUpClass(cls):
        spec = importlib.util.spec_from_file_location(
            "verify_ebuilds", Path(__file__).resolve().parent.parent / "scripts" / "ci" / "verify-ebuilds.py")
        cls.v = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(cls.v)

    def test_patches_array_is_checked_in_order(self):
        text = 'PATCHES=(\n\t"${FILESDIR}/0001-a.patch"\n\t"${FILESDIR}"/0002-b.diff\n)\n'
        self.assertEqual(self.v.patches_in(text), (["0001-a.patch", "0002-b.diff"], []))

    def test_conditional_dynamic_and_custom_prepare_patches_are_not_checked(self):
        text = ('PATCHES=( "${FILESDIR}/${P}-x.patch" )\n'
                'use foo && PATCHES+=( "${FILESDIR}/cond.patch" )\n'
                'src_prepare() {\n\tdefault\n\teapply "${FILESDIR}/elsewhere.patch"\n}\n'
                '# PATCHES=( "${FILESDIR}/commented.patch" )\n')
        applied, notes = self.v.patches_in(text)
        self.assertEqual(applied, [])
        joined = " ".join(notes)
        for name in ("cond.patch", "elsewhere.patch"):
            self.assertIn(name, joined)
        self.assertNotIn("commented.patch", joined)

    def test_every_overlay_ebuild_parses(self):
        root = Path(__file__).resolve().parent.parent
        n = 0
        for eb in root.glob("*/*/*.ebuild"):
            applied, _ = self.v.patches_in(eb.read_text(encoding="utf-8"))
            for name in applied:
                self.assertTrue((eb.parent / "files" / name).is_file(), f"{eb}: {name} missing from files/")
            n += 1
        self.assertGreater(n, 30)


if __name__ == "__main__":
    unittest.main()
