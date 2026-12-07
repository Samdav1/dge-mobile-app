import argparse
import json
import re
from functools import partial
from http.cookies import CookieError, SimpleCookie
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import unquote, urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

HOST = "127.0.0.1:8766"
ORIGIN = "http://" + HOST
BACKEND = "https://dge-backend-production.up.railway.app"
COOKIE_NAME = "dge_local_refresh"
COOKIE_PATH = "/backend/auth/"
AUTH_PATHS = {"/backend/auth/token", "/backend/auth/refresh", "/backend/auth/logout"}
ROTATION_PATHS = {"/backend/auth/refresh", "/backend/auth/logout"}
BUILD = Path(__file__).resolve().parents[1] / "build" / "web"


def read_key(env_file):
    match = re.search(
        r"(?m)^[ \t]*(?:export[ \t]+)?API_KEY[ \t]*=[ \t]*([^\r\n]+)",
        env_file.read_text(),
    )
    if not match:
        raise SystemExit("API_KEY is missing")
    value = match[1].strip()
    key = value.split(value[0], 2)[1] if value.startswith(('"', "'")) else (
        value.split(" #", 1)[0].rstrip()
    )
    if not key:
        raise SystemExit("API_KEY is empty")
    return key


def cookie_value(header, name):
    try:
        cookie = SimpleCookie(header).get(name)
        return cookie.value if cookie is not None else None
    except CookieError:
        return None


def session_cookie(token):
    cookie = SimpleCookie({COOKIE_NAME: token or ""})
    cookie[COOKIE_NAME]["path"] = COOKIE_PATH
    cookie[COOKIE_NAME]["httponly"] = True
    cookie[COOKIE_NAME]["samesite"] = "Strict"
    cookie[COOKIE_NAME]["max-age"] = 7 * 24 * 60 * 60 if token else 0
    return cookie[COOKIE_NAME].OutputString()


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None

opener = build_opener(NoRedirect())

class Gateway(SimpleHTTPRequestHandler):
    def __init__(self, *args, api_key, **kwargs):
        self.api_key = api_key
        super().__init__(*args, **kwargs)

    def log_message(self, *_):
        pass

    def permitted(self):
        return (self.headers.get("Host") == HOST
                and self.headers.get("Origin") in (None, ORIGIN)
                and self.headers.get("Sec-Fetch-Site") in (None, "same-origin", "none"))

    def proxy(self):
        if not self.permitted():
            self.send_error(403)
            return

        parts = urlsplit(self.path)
        path = unquote(parts.path)
        job_image = (
            self.command in ("GET", "HEAD")
            and re.fullmatch(
                r"/static/posted_jobs/[0-9a-f-]{36}\.(jpg|jpeg|png|webp)",
                path,
                re.IGNORECASE,
            )
        )
        if not job_image and (
                not re.fullmatch(r"/backend/[A-Za-z0-9_.~/\-]+", path)
                or any(segment in (".", "..") for segment in path.split("/"))
                or path.startswith(("/backend/super_admin", "/backend/admin"))):
            self.send_error(404)
            return

        target = (BACKEND + path if job_image
                  else BACKEND + "/v1/" + parts.path[len("/backend/"):])
        if path in ROTATION_PATHS:
            refresh = cookie_value(self.headers.get("Cookie", ""), COOKIE_NAME)
            if not refresh:
                self.send_response(401)
                self.send_header("Content-Length", "0")
                self.send_header("Cache-Control", "no-store")
                self.end_headers()
                return
            target += "?" + urlencode({"refresh_token": refresh})
        elif parts.query:
            target += "?" + parts.query
        headers = {name: self.headers[name] for name in ("Accept", "Authorization", "Content-Type")
                   if name in self.headers}
        if job_image:
            headers.pop("Authorization", None)
        headers["X-API-KEY"] = self.api_key
        length = int(self.headers.get("Content-Length", 0))
        if length < 0 or length > 110 * 1024 * 1024:
            self.send_error(413)
            return
        data = self.rfile.read(length) if length else None
        try:
            response = opener.open(Request(target, data=data, headers=headers, method=self.command), timeout=45)
        except HTTPError as error:
            if 300 <= error.code < 400:
                self.send_error(502, "Unexpected upstream redirect")
                return
            response = error
        except (URLError, TimeoutError):
            self.send_error(502, "Backend unavailable")
            return
        with response:
            body = response.read()
            rotated = None
            content_type = response.headers.get("Content-Type")
            if job_image:
                if response.status != 200:
                    self.send_error(response.status)
                    return
                if content_type not in ("image/jpeg", "image/png", "image/webp"):
                    self.send_error(502)
                    return
            transformed = path in AUTH_PATHS - {"/backend/auth/logout"} and response.status == 200
            if transformed:
                try:
                    payload = json.loads(body)
                    from_body = payload.pop("refresh_token", None)
                    rotated = from_body if isinstance(from_body, str) and from_body else None
                    if rotated is None:
                        rotated = next(
                            (token for header in response.headers.get_all("Set-Cookie", [])
                             if (token := cookie_value(header, "refresh_token"))),
                            None,
                        )
                    if not rotated or not payload.get("access_token"):
                        raise ValueError("Incomplete session")
                    payload["session_transport"] = "cookie"
                    body = json.dumps(payload).encode()
                    content_type = "application/json"
                except (AttributeError, ValueError):
                    self.send_error(502, "Backend session unavailable")
                    return
            self.send_response(response.status)
            if content_type:
                self.send_header("Content-Type", content_type)
            if job_image:
                self.send_header("X-Content-Type-Options", "nosniff")
            if not transformed and response.headers.get("Content-Encoding"):
                self.send_header("Content-Encoding", response.headers["Content-Encoding"])
            if rotated:
                self.send_header("Set-Cookie", session_cookie(rotated))
            elif path == "/backend/auth/logout" and response.status in (200, 401, 404):
                self.send_header("Set-Cookie", session_cookie(None))
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(body)

    def do_GET(self):
        if self.path.startswith(("/backend/", "/static/posted_jobs/")):
            self.proxy()
        elif self.permitted():
            super().do_GET()
        else:
            self.send_error(403)

    def do_HEAD(self):
        if self.path.startswith(("/backend/", "/static/posted_jobs/")):
            self.proxy()
        elif self.permitted():
            super().do_HEAD()
        else:
            self.send_error(403)

    do_POST = do_PUT = do_PATCH = do_DELETE = proxy

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Serve the local Flutter web preview.")
    parser.add_argument("--env-file", required=True, type=Path)
    args = parser.parse_args()
    if not (BUILD / "index.html").is_file():
        raise SystemExit("Build the Flutter web preview first.")
    server = ThreadingHTTPServer(("127.0.0.1", 8766), partial(
        Gateway, directory=str(BUILD), api_key=read_key(args.env_file)))
    print("Local authentication preview listening at " + ORIGIN, flush=True)
    server.serve_forever()
