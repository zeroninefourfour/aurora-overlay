"""Unit tests for scripts/train_gate.py (run: python3 -m unittest discover -s tests)."""
import importlib.util
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "scripts" / "train_gate.py"
spec = importlib.util.spec_from_file_location("train_gate", SCRIPT)
tg = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tg)

MAP = {"train_components": ["aura", "kernel-aurora"], "train_packages": ["sys-boot/aura", "sys-kernel/aurora-sources"]}
SOURCES = {
    "aura": {"version": "1", "commit": "a1"},
    "kernel-aurora": {"version": "7", "commit": "k1"},
    "aurora-platform": {"version": "0.1", "commit": "p1"},
}


def write(path: Path, text: str):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


class Repo(unittest.TestCase):
    def git(self, *a):
        subprocess.run(["git", "-C", str(self.root), "-c", "user.name=t", "-c", "user.email=t@t", *a],
                       check=True, capture_output=True)

    def setUp(self):
        self._td = tempfile.TemporaryDirectory()
        self.addCleanup(self._td.cleanup)
        self.root = Path(self._td.name)
        self.git("init", "-q", "-b", "main")
        write(self.root / "scripts" / "payload-map.json", json.dumps(MAP))
        write(self.root / "scripts" / "sources.json", json.dumps(SOURCES, indent=2))
        write(self.root / "sys-boot" / "aura" / "aura-1.ebuild", "EAPI=8\n")
        write(self.root / "sys-kernel" / "aurora-sources" / "files" / "config", "c\n")
        write(self.root / "sys-apps" / "other" / "other-1.ebuild", "EAPI=8\n")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "base")

    def touched(self, base=None):
        comps, pkgs = tg.load_train(self.root)
        return tg.touched(self.root, base, comps, pkgs)

    def set_pin(self, name, commit):
        p = self.root / "scripts" / "sources.json"
        d = json.loads(p.read_text())
        d[name]["commit"] = commit
        p.write_text(json.dumps(d, indent=2))

    def run_gate(self, *args):
        return tg.main(["--repo", str(self.root), *args])


class Touched(Repo):
    def test_clean_tree_touches_nothing(self):
        self.assertEqual(self.touched(), [])

    def test_unrelated_package_and_pin_do_not_touch_the_train(self):
        write(self.root / "sys-apps" / "other" / "other-2.ebuild", "EAPI=8\n")
        self.set_pin("aurora-platform", "p2")
        self.assertEqual(self.touched(), [])

    def test_train_package_file_touches_it(self):
        write(self.root / "sys-kernel" / "aurora-sources" / "files" / "config", "changed\n")
        self.assertEqual(self.touched(), ["sys-kernel/aurora-sources"])

    def test_new_untracked_file_in_a_train_package_counts(self):
        write(self.root / "sys-boot" / "aura" / "aura-2.ebuild", "EAPI=8\n")
        self.assertEqual(self.touched(), ["sys-boot/aura"])

    def test_pin_of_a_train_component_touches_it(self):
        self.set_pin("kernel-aurora", "k2")
        self.assertEqual(self.touched(), ["kernel-aurora (pin)"])

    def test_base_mode_uses_the_merge_base_not_the_tip(self):
        self.git("checkout", "-q", "-b", "sync")
        write(self.root / "sys-apps" / "other" / "other-2.ebuild", "EAPI=8\n")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "bot: unrelated bump")
        self.git("checkout", "-q", "main")
        write(self.root / "sys-boot" / "aura" / "aura-2.ebuild", "EAPI=8\n")  # main moves on, in the train
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "main: aura")
        self.git("checkout", "-q", "sync")
        self.assertEqual(self.touched("main"), [])

    def test_base_mode_sees_what_the_branch_changed(self):
        self.git("checkout", "-q", "-b", "sync")
        self.set_pin("aura", "a2")
        write(self.root / "sys-boot" / "aura" / "aura-2.ebuild", "EAPI=8\n")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "bot: aura")
        self.assertEqual(self.touched("main"), ["sys-boot/aura", "aura (pin)"])


class Decision(Repo):
    def test_unrelated_pr_is_not_held_back_by_pending_train_items(self):
        write(self.root / "sys-apps" / "other" / "other-2.ebuild", "EAPI=8\n")
        self.assertEqual(self.run_gate("--worktree", "--pending", "aura,mesa-aurora", "--fail-if-blocked"), 0)

    def test_partial_train_with_pending_items_is_blocked(self):
        self.set_pin("kernel-aurora", "k2")
        self.assertEqual(self.run_gate("--worktree", "--pending", "aura", "--fail-if-blocked"), 1)

    def test_whole_train_ported_is_fine(self):
        self.set_pin("kernel-aurora", "k2")
        self.assertEqual(self.run_gate("--worktree", "--pending", "", "--fail-if-blocked"), 0)

    def test_blocked_is_only_a_failure_when_asked_for(self):
        self.set_pin("kernel-aurora", "k2")
        self.assertEqual(self.run_gate("--worktree", "--pending", "aura"), 0)

    def test_unresolved_train_payload_drift_counts_as_pending(self):
        write(self.root / "sys-boot" / "aura" / "aura-2.ebuild", "EAPI=8\n")
        self.assertEqual(self.run_gate("--worktree", "--drift-train", "true", "--fail-if-blocked"), 1)
        self.assertEqual(self.run_gate("--worktree", "--drift-train", "false", "--fail-if-blocked"), 0)

    def test_reads_what_the_other_scripts_wrote(self):
        out = self.root / "outputs"
        out.write_text("has_changes=true\ntrain_pending=aura\ndrift_left=false\ndrift_train=false\n")
        self.set_pin("kernel-aurora", "k2")
        self.assertEqual(self.run_gate("--worktree", "--outputs", str(out), "--fail-if-blocked"), 1)

    def test_github_output_and_report_banner(self):
        report = self.root / "report.md"
        report.write_text("## Summary\n")
        gho = self.root / "gho"
        self.set_pin("kernel-aurora", "k2")
        self.run_gate("--worktree", "--pending", "aura", "--report", str(report), "--github-output", str(gho))
        self.assertIn("train_blocked=true", gho.read_text())
        text = report.read_text()
        self.assertTrue(text.startswith("> **Merge blocked"))
        self.assertIn("`kernel-aurora (pin)`", text)
        self.assertTrue(text.rstrip().endswith("## Summary"))

    def test_unrelated_pr_gets_a_heads_up_not_a_block(self):
        report = self.root / "report.md"
        gho = self.root / "gho"
        write(self.root / "sys-apps" / "other" / "other-2.ebuild", "EAPI=8\n")
        self.run_gate("--worktree", "--pending", "aura", "--report", str(report), "--github-output", str(gho))
        self.assertIn("train_blocked=false", gho.read_text())
        self.assertTrue(report.read_text().startswith("> **Heads-up:**"))

    def test_nothing_pending_leaves_the_report_alone(self):
        report = self.root / "report.md"
        report.write_text("## Summary\n")
        self.run_gate("--worktree", "--pending", "", "--report", str(report))
        self.assertEqual(report.read_text(), "## Summary\n")


class RealRepo(unittest.TestCase):
    def test_current_tree_touches_nothing_against_itself(self):
        root = SCRIPT.parent.parent
        comps, pkgs = tg.load_train(root)
        self.assertTrue(comps and pkgs)
        self.assertEqual(tg.touched(root, "HEAD", comps, pkgs), [])


if __name__ == "__main__":
    unittest.main()
