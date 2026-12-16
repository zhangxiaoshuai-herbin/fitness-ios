"""Optional check of the two configured public pages without a signed-in session."""

from html.parser import HTMLParser
from http.client import HTTPException
from urllib.error import HTTPError
from urllib.request import HTTPRedirectHandler, Request, build_opener


class DirectOnly(HTTPRedirectHandler):
    # Keep checks at the two exact URLs supplied for the public App Store listing.
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


class PageContent(HTMLParser):
    def __init__(self, source):
        super().__init__()
        self.main = False
        self.text = []
        self.links = []
        self.feed(source)
        self.close()

    def handle_starttag(self, tag, attrs):
        if tag == "main":
            self.main = True
        if tag == "a":
            self.links.append(dict(attrs).get("href"))
        if tag == "base":
            raise ValueError("页面改变了链接基址，请检查部署版本。")

    def handle_endtag(self, tag):
        if tag == "main":
            self.main = False

    def handle_data(self, data):
        if self.main:
            self.text.extend(data.split())

    def signature(self):
        return "".join(self.text), self.links


def fetch_page(url):
    request = Request(url, headers={"Accept": "text/html", "Cache-Control": "no-cache"})
    with build_opener(DirectOnly()).open(request, timeout=12) as response:
        if response.status != 200 or response.headers.get_content_type() != "text/html":
            raise ValueError("没有返回正常的 HTML 页面。")
        limit = 1024 * 1024
        content = response.read(limit + 1)
        if len(content) > limit:
            raise ValueError("收到的内容超过 1 MB，请核对部署地址。")
        return content.decode("utf-8-sig")


def check_pages(base, files, fetch=fetch_page):
    errors = []
    for name in ("privacy.html", "support.html"):
        expected = PageContent(files["release-pages/" + name]).signature()
        try:
            current = PageContent(fetch(f"{base}/{name}")).signature()
            if not expected[0] or not expected[1] or expected != current:
                errors.append(f"{name} 正文或链接不符。请检查旧版本、登录页或未填的占位符。")
        except HTTPError as error:
            error.close()
            errors.append(f"{name} 返回 HTTP {error.code}。请提供无需登录或跳转的直接地址。")
        except (OSError, HTTPException, ValueError) as error:
            errors.append(f"{name} 无法读取。{error}")
    if errors:
        raise ValueError("\n".join(errors))
