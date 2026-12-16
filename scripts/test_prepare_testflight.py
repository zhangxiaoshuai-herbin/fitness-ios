"""Check the offline generator on copies of the repository templates."""

import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from prepare_testflight import BEGIN, ROOT, load_config, prepare


class PreparationTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.path = self.root / "release-config.local.json"
        self.data = {
            "bundle_id": "cn.trainingdiary.calendar",
            "integration_name": '训练日历 "iOS": #1 \\ ASC',
            "pages_base_url": "https://help.trainingdiary.cn/ios/",
            "operator": '训练 & <日历> "甲"',
            "support_email": "daily.fit+ios@trainingdiary.cn",
            "effective_date": "2028-02-29",
            "last_build_number": 41,
        }
        self.sources = {}
        for name in ("codemagic.yaml", "codemagic-testflight.example.yaml", "project.yml",
                     "release-pages/privacy.html", "release-pages/support.html"):
            self.sources[name] = (ROOT / name).read_bytes()
            (self.root / name).parent.mkdir(exist_ok=True)
            (self.root / name).write_bytes(self.sources[name])
        self.save()

    def save(self, **edits):
        self.path.write_text(json.dumps({**self.data, **edits}, ensure_ascii=False), encoding="utf-8-sig")

    def test_only_outputs_reviewable_files(self):
        output = prepare(self.path, self.root)
        self.assertEqual(self.root / "build/testflight", output)
        self.assertEqual({p.relative_to(output).as_posix() for p in output.rglob("*") if p.is_file()},
                         set(self.sources) - {"codemagic-testflight.example.yaml"})
        for name, content in self.sources.items():
            self.assertEqual((self.root / name).read_bytes(), content)
        project = (output / "project.yml").read_text(encoding="utf-8")
        for suffix in ("", ".tests", ".uitests"):
            self.assertIn(f'PRODUCT_BUNDLE_IDENTIFIER: "cn.trainingdiary.calendar{suffix}"', project)
        self.assertIn("com.fitnessprototype.motion.mac-tests", project)
        self.assertIn('CURRENT_PROJECT_VERSION: "42"', project)

    def test_untriggered_workflow_uses_matching_signing_and_build_settings(self):
        output = prepare(self.path, self.root)
        settings = (output / "codemagic.yaml").read_text(encoding="utf-8")
        source = (self.root / "codemagic.yaml").read_text(encoding="utf-8")
        self.assertEqual(settings.partition(BEGIN)[0].rstrip(), source.partition(BEGIN)[0].rstrip())
        workflow = settings.split("  ios-testflight:\n")[1]
        self.assertNotIn("triggering:", workflow)
        self.assertNotIn("submit_to_", workflow)
        self.assertNotIn("{{", workflow)
        self.assertIn("app_store_connect: " + json.dumps(self.data["integration_name"], ensure_ascii=False), workflow)
        for key in ("bundle_identifier", "FITNESS_BUNDLE_ID"):
            self.assertIn(f'{key}: "cn.trainingdiary.calendar"', workflow)
        self.assertIn('FITNESS_BUILD_OFFSET: "41"', workflow)
        self.assertIn('FITNESS_PRIVACY_POLICY_URL: "https://help.trainingdiary.cn/ios/privacy.html"', workflow)
        self.assertIn('FITNESS_SUPPORT_URL: "https://help.trainingdiary.cn/ios/support.html"', workflow)
        script = workflow.split("script: |")[-1]
        self.assertIn("export FITNESS_BUILD_NUMBER", script)
        self.assertIn('CURRENT_PROJECT_VERSION=$FITNESS_BUILD_NUMBER"', script)
        self.assertLess(script.index("build-ipa"), script.index("verify_release_bundle.py"))

    def test_escaped_contact_details_and_date(self):
        output = prepare(self.path, self.root)
        privacy = (output / "release-pages/privacy.html").read_text(encoding="utf-8")
        support = (output / "release-pages/support.html").read_text(encoding="utf-8")
        for page in (privacy, support):
            self.assertNotIn("{{", page)
            self.assertIn("训练 &amp; &lt;日历&gt; &quot;甲&quot;", page)
        self.assertIn("2028-02-29", privacy)
        self.assertIn('href="mailto:daily.fit+ios@trainingdiary.cn"', support)
        self.assertIn('href="support.html"', privacy)
        self.assertIn('href="privacy.html"', support)

    def test_regeneration_after_copying_yaml_back(self):
        del self.data["last_build_number"]
        self.save()
        output = prepare(self.path, self.root)
        self.assertIn('CURRENT_PROJECT_VERSION: "1"', (output / "project.yml").read_text(encoding="utf-8"))
        for name in ("project.yml", "codemagic.yaml"):
            (self.root / name).write_bytes((output / name).read_bytes())
        self.save(bundle_id="cn.trainingdiary.lift")
        prepare(self.path, self.root)
        workflows = (output / "codemagic.yaml").read_text(encoding="utf-8")
        self.assertEqual(workflows.count("  ios-testflight:"), 1)
        self.assertEqual(workflows.count("  ios-simulator:"), 1)
        self.assertIn('FITNESS_BUILD_OFFSET: "0"', workflows)
        self.assertIn("cn.trainingdiary.lift.uitests", (output / "project.yml").read_text(encoding="utf-8"))
        self.assertNotIn("cn.trainingdiary.calendar", workflows)

    def test_rejects_example_secrets_duplicates_and_missing_fields(self):
        with self.assertRaises(ValueError):
            load_config(ROOT / "release-config.example.json")
        for key in self.data.keys() - {"last_build_number"}:
            self.save(**{key: None})
            with self.subTest(key=key), self.assertRaises(ValueError):
                load_config(self.path)
        for key in ("private_key", "password", "app_store_connect_key", "extra"):
            self.save(**{key: "secret-must-not-appear"})
            with self.subTest(key=key), self.assertRaises(ValueError) as failure:
                load_config(self.path)
            self.assertNotIn("secret-must-not-appear", str(failure.exception))
        self.path.write_text('{"operator": "A", "operator": "B"}', encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "重复"):
            load_config(self.path)

    def test_rejects_unsafe_and_malformed_fields_before_any_write(self):
        cases = {
            "bundle_id": ["com.example.Fit", "com.fitnessprototype.calendar", "cc.fit.uitests", "bad..id", "cn.app.*"],
            "integration_name": ["", "name\ntriggering:", "${SECRET}", "-----BEGIN PRIVATE KEY-----"],
            "operator": ["{{运营者名称}}", "待填写", "password=foo", "\u2028"],
            "pages_base_url": ["http://fit.cn", "https://example.org", "https://user:pass@fit.cn",
                               "https://localhost", "https://127.0.0.1", "https://fit.cn:99999",
                               "https://fit.cn/app?a=1", "https://fit.cn/#1", "https://fit.cn/../app",
                               "https://fit.cn/%2e%2e", "https://fit.cn/a b"],
            "support_email": ["support@example.com", "mailto:a@fit.cn", "a..b@fit.cn", "a@b", "a@fit.cn?cc=x"],
            "effective_date": ["2027-02-29", "20261216", "2026-10-22T00:00"],
            "last_build_number": ["1", -1, True, 2.5, None],
        }
        for key, values in cases.items():
            for value in values:
                self.save(**{key: value})
                with self.subTest(field=key, value=value), self.assertRaises(ValueError):
                    prepare(self.path, self.root)
        self.assertFalse((self.root / "build").exists())

    def test_changed_templates_cannot_silently_corrupt_existing_output(self):
        output = prepare(self.path, self.root)
        previous = (output / "codemagic.yaml").read_bytes()
        self.save(bundle_id="cn.trainingdiary.changed")
        for name, change in (
            ("project.yml", lambda text: text.replace("  FitnessTests:", "  OtherTests:")),
            ("codemagic.yaml", lambda text: text + "\n  ios-testflight:\n    name: hand-written\n"),
            ("release-pages/support.html", lambda text: text.replace("{{支持邮箱}}", "old@email.cn")),
        ):
            source = self.root / name
            source.write_text(change(source.read_text(encoding="utf-8")), encoding="utf-8")
            with self.subTest(template=name), self.assertRaises(ValueError):
                prepare(self.path, self.root)
            self.assertEqual(previous, (output / "codemagic.yaml").read_bytes())
            source.write_bytes(self.sources[name])


if __name__ == "__main__":
    unittest.main()
