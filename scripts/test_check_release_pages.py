"""Mocked responses only. Never send release metadata during tests."""

from email.message import Message
from io import BytesIO
from unittest import TestCase
from unittest.mock import patch
from urllib.error import HTTPError

from check_release_pages import DirectOnly, check_pages, fetch_page
from prepare_testflight import ROOT, render_files


class PublishedPagesTests(TestCase):
    def setUp(self):
        self.base = "https://help.example.test/app"
        self.files = render_files({
            "bundle_id": "cn.trainingdiary.calendar", "integration_name": "Demo",
            "pages_base_url": self.base, "operator": "甲 & 乙", "effective_date": "2026-10-17",
            "support_email": "contact@example.test", "last_build_number": 0,
        }, ROOT)

    def page(self, url):
        return self.files["release-pages/" + url.rsplit("/", 1)[1]]

    def test_only_exact_configured_pages_checked(self):
        calls = []

        def serve(url):
            calls.append(url)
            return self.page(url).replace("\n", " ").replace("&amp;", "&#38;")

        check_pages(self.base, self.files, serve)
        self.assertEqual(calls, [self.base + "/privacy.html", self.base + "/support.html"])

    def test_success_status_is_not_proof_of_access_or_current_version(self):
        for serve in (lambda _: "<main>请登录</main>",
                      lambda url: self.page(url).replace("甲 &amp; 乙", "{{运营者名称}}"),
                      lambda url: self.page(url).replace("2026-10-17", "2026-10-16"),
                      lambda url: self.page(url).replace("mailto:contact", "mailto:old"),
                      lambda url: self.page(url).replace('href="privacy.html"', 'href="/other"'),
                      lambda url: '<base href="/other/">' + self.page(url)):
            with self.subTest(serve=serve), self.assertRaises(ValueError):
                check_pages(self.base, self.files, serve)

    def test_redirects_and_timeouts_are_reported_together(self):
        self.assertIsNone(DirectOnly().redirect_request(None, None, 302, "", {}, "https://example.test"))

        def fail(url):
            if url.endswith("support.html"):
                raise TimeoutError("超时")
            raise HTTPError(url, 302, "Moved", {}, None)

        with self.assertRaises(ValueError) as caught:
            check_pages(self.base, self.files, fail)
        self.assertIn("privacy.html 返回 HTTP 302", str(caught.exception))
        self.assertIn("support.html 无法读取", str(caught.exception))

    @patch("check_release_pages.build_opener")
    def test_anonymous_html_only(self, opener):
        for mime, data, valid in (("text/html", b"<main>ok</main>", True),
                                  ("application/json", b"{}", False),
                                  ("text/html", b"x" * (1024 * 1024 + 1), False)):
            stream = BytesIO(data)
            stream.status = 200
            stream.headers = Message()
            stream.headers["Content-Type"] = mime
            opener.return_value.open.return_value = stream
            if valid:
                self.assertEqual(fetch_page(self.base + "/privacy.html"), data.decode())
                request = opener.return_value.open.call_args.args[0]
                self.assertEqual(request.get_method(), "GET")
                self.assertIsNone(request.data)
                self.assertFalse(request.has_header("Cookie"))
                self.assertFalse(request.has_header("Authorization"))
            else:
                with self.assertRaises(ValueError):
                    fetch_page(self.base + "/privacy.html")
