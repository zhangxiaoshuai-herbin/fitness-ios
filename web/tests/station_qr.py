"""Check real, rendered one-use codes without contacting the public station service."""
import os
import random
import uuid
from pathlib import Path
from urllib.parse import urlsplit

import cv2
import numpy as np
from playwright.sync_api import sync_playwright


def decode(png):
    image = cv2.imdecode(np.frombuffer(png, dtype=np.uint8), cv2.IMREAD_GRAYSCALE)
    value = cv2.QRCodeDetector().detectAndDecode(image)[0]
    # OpenCV's default finder occasionally misses a valid alignment pattern.
    # Try a second finder on the same pixels only when no text was decoded.
    if not value and hasattr(cv2, "QRCodeDetectorAruco"):
        value = cv2.QRCodeDetectorAruco().detectAndDecode(image)[0]
    return value


def check(browser, base, width, tokens):
    root = Path(__file__).resolve().parents[1] / "dist"
    page = browser.new_page(viewport={"width": width, "height": 874}, device_scale_factor=1,
                            service_workers="block")
    page.set_default_timeout(5000)

    def serve(route):
        path = urlsplit(route.request.url).path
        if path == "/api/station/open":
            route.fulfill(json={"id": station, "control": "fixture"})
        elif path == "/api/station/host":
            route.fulfill(json={"ticket": ticket})
        elif path.startswith("/api/"):
            route.fulfill(json={})
        else:
            asset = root / (path.lstrip("/") or "index.html")
            if asset.is_file() and root in asset.resolve().parents:
                route.fulfill(path=asset)
            else:
                route.abort()

    page.route("**/*", serve)
    page.add_init_script("navigator.mediaDevices.getUserMedia=async()=>new MediaStream()")
    page.goto(base + "#station")
    page.locator("#station-preset").select_option("legpress")
    code = page.locator("#station-code svg")
    toggle = page.locator("#station-open")
    for index, (station, ticket) in enumerate(tokens):
        toggle.click()
        code.wait_for()
        expected = f"{base}#pair/{station}/{ticket}/legpress"
        assert page.locator("#station-link").get_attribute("href") == expected
        assert code.evaluate("""s => {
            const r=s.getBoundingClientRect();
            return r.width===r.height && r.width===s.viewBox.baseVal.width &&
                   r.left>=0 && r.right<=innerWidth;
        }"""), (index, width, code.bounding_box())
        assert decode(code.screenshot()) == expected, (index, width, base)
        toggle.click()
        code.wait_for(state="detached")
    print("PASS station QR", width, len(tokens), urlsplit(base).hostname, flush=True)
    page.context.close()


if __name__ == "__main__":
    seed = random.Random(71)
    cv2.setNumThreads(1)
    with sync_playwright() as pw:
        browser = pw.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
        for origin in ("http://127.0.0.1:58312/", "https://fitness-calendar-training.zhw445611.chatgpt.site/"):
            pairs = [[str(uuid.UUID(int=seed.getrandbits(128), version=4)) for _ in range(2)] for _ in range(24)]
            for screen in (402, 320):
                check(browser, origin, screen, pairs)
        browser.close()
