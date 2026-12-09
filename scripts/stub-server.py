"""A stand-in for NextNamaz's /api/screens/<id>/times, for CI runs without a
real test screen (pull requests from forks get no secrets)."""
import json
import re
from http.server import BaseHTTPRequestHandler, HTTPServer

TIMES = {"fajr": "06:40", "sunrise": "08:40", "dhuhr": "12:06", "asr": "13:17", "maghrib": "15:30", "isha": "17:23"}


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if re.fullmatch(r"/api/screens/[0-9a-f-]{36}/times", self.path):
            body, status = json.dumps({"times": TIMES}).encode(), 200
        else:
            body, status = json.dumps({"error": "No such screen"}).encode(), 404
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(body)


HTTPServer(("127.0.0.1", 3100), Handler).serve_forever()
