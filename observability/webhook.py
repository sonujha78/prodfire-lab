import json
from http.server import BaseHTTPRequestHandler, HTTPServer

class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        for a in body["alerts"]:
            labels = a["labels"]
            print(f"NOTIFY {a['status'].upper()} {labels['alertname']} severity={labels.get('severity')}", flush=True)
        self.send_response(200)
        self.end_headers()

HTTPServer(("0.0.0.0", 5001), Handler).serve_forever()
