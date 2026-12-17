import json
from http.server import BaseHTTPRequestHandler, HTTPServer


class Handler(BaseHTTPRequestHandler):
    def send_json(self, status, payload):
        body = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/health":
            return self.send_json(200, {"status": "ok", "app": "raumvolumen"})
        self.send_json(200, {
            "app": "raumvolumen",
            "usage": "POST /calculate with JSON: length, width, height (meters)"
        })

    def do_POST(self):
        if self.path != "/calculate":
            return self.send_json(404, {"error": "Use POST /calculate"})
        try:
            length = int(self.headers.get("Content-Length", "0"))
            data = json.loads(self.rfile.read(length))
            values = [float(data[k]) for k in ("length", "width", "height")]
            if any(v <= 0 for v in values):
                raise ValueError("All dimensions must be greater than zero")
            volume = values[0] * values[1] * values[2]
            self.send_json(200, {
                "length_m": values[0],
                "width_m": values[1],
                "height_m": values[2],
                "volume_m3": round(volume, 2)
            })
        except (KeyError, ValueError, TypeError, json.JSONDecodeError) as exc:
            self.send_json(400, {"error": str(exc) or "Invalid JSON input"})

    def log_message(self, fmt, *args):
        print(f"[raumvolumen] {self.address_string()} - {fmt % args}")


if __name__ == "__main__":
    print("raumvolumen listening on :8080")
    HTTPServer(("0.0.0.0", 8080), Handler).serve_forever()
