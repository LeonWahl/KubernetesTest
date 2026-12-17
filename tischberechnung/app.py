import json
from http.server import BaseHTTPRequestHandler, HTTPServer


def count_for_orientation(room_l, room_w, table_l, table_w):
    return int(room_l // table_l) * int(room_w // table_w)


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
            return self.send_json(200, {"status": "ok", "app": "tischberechnung"})
        self.send_json(200, {
            "app": "tischberechnung",
            "usage": "POST /calculate with room_length, room_width, table_length, table_width (meters)"
        })

    def do_POST(self):
        if self.path != "/calculate":
            return self.send_json(404, {"error": "Use POST /calculate"})
        try:
            length = int(self.headers.get("Content-Length", "0"))
            data = json.loads(self.rfile.read(length))
            room_l, room_w, table_l, table_w = [
                float(data[k]) for k in
                ("room_length", "room_width", "table_length", "table_width")
            ]
            if any(v <= 0 for v in (room_l, room_w, table_l, table_w)):
                raise ValueError("All dimensions must be greater than zero")

            normal = count_for_orientation(room_l, room_w, table_l, table_w)
            rotated = count_for_orientation(room_l, room_w, table_w, table_l)
            self.send_json(200, {
                "tables_normal_orientation": normal,
                "tables_rotated_orientation": rotated,
                "max_tables": max(normal, rotated),
                "note": "Simple grid calculation; no clearance, walkways or doors are considered."
            })
        except (KeyError, ValueError, TypeError, json.JSONDecodeError) as exc:
            self.send_json(400, {"error": str(exc) or "Invalid JSON input"})

    def log_message(self, fmt, *args):
        print(f"[tischberechnung] {self.address_string()} - {fmt % args}")


if __name__ == "__main__":
    print("tischberechnung listening on :8080")
    HTTPServer(("0.0.0.0", 8080), Handler).serve_forever()
