"""A local server between Emacs and the package archives.

package.el tries every download once, so with thousands of downloads some fail.
This server retries them and keeps the files for the other Emacs processes.
"""
import concurrent.futures as cf
import http.server
import os
import pathlib
import shutil
import tempfile
import threading
import time
import urllib.error
import urllib.request

ARCHIVES = {"melpa": "https://melpa.org/packages/", "gnu": "https://elpa.gnu.org/packages/",
            "nongnu": "https://elpa.nongnu.org/nongnu/"}
WAIT = (1, 2, 4, 8, 15, 30, 60)


def download(url):
    """The content of URL. A missing file is an error at once, all else is retried."""
    for wait in (*WAIT, None):
        try:
            with urllib.request.urlopen(url, timeout=60) as response:
                return response.read()
        except urllib.error.HTTPError as error:
            failure = error
            if error.code in (404, 410):
                break
        except OSError as error:
            failure = error
        if wait:
            asked = getattr(failure, "headers", None) and failure.headers.get("Retry-After", "")
            time.sleep(min(int(asked), 120) if asked and asked.isdigit() else wait)
    print(f"  download failed: {url}: {failure}", flush=True)
    raise failure


class Server:
    """Set CI_ARCHIVES to the address of a caching server while in use."""

    def __enter__(self):
        self.cache = pathlib.Path(tempfile.mkdtemp(prefix="spacemacs-ci-archives."))
        self.locks, self.lock = {}, threading.Lock()
        self.failed = 0  # downloads
        outer = self

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                try:
                    data = outer.get(self.path)
                except (OSError, KeyError, ValueError) as error:
                    self.send_error(getattr(error, "code", 502))
                    return
                self.send_response(200)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

            def do_POST(self):  # a list of files to fetch now, see start.el
                names = self.rfile.read(int(self.headers["Content-Length"])).decode().split()
                with cf.ThreadPoolExecutor(8) as pool:
                    for future in [pool.submit(outer.get, "/" + name) for name in names]:
                        future.exception()
                self.send_response(200)
                self.send_header("Content-Length", "0")
                self.end_headers()

            def log_message(self, *_):
                pass

        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.server.daemon_threads = True
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        os.environ["CI_ARCHIVES"] = f"http://127.0.0.1:{self.server.server_port}/"
        return self

    def get(self, path):
        _, archive, name = path.split("/")
        url = ARCHIVES[archive] + name
        with self.lock:
            lock = self.locks.setdefault(url, threading.Lock())
        with lock:  # the same file is only fetched once
            file = self.cache / f"{archive}-{name}"
            if not file.exists():
                try:
                    file.write_bytes(download(url))
                except OSError:
                    self.failed += 1
                    raise
            return file.read_bytes()

    def refresh(self):
        """Forget the package lists: the archives may have replaced a version."""
        for file in self.cache.glob("*-archive-contents*"):
            file.unlink(missing_ok=True)

    def __exit__(self, *_):
        self.server.shutdown()
        os.environ.pop("CI_ARCHIVES", None)
        shutil.rmtree(self.cache, ignore_errors=True)
