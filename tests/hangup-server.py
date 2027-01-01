"""Serves one folder with Range support, and hangs up half way through the first request.  Usage: hangup-server.py <folder> <file for the port>"""
import http.server, os, re, sys
folder, port_file = sys.argv[1:3]; first = True
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        global first
        path = os.path.join(folder, self.path.lstrip("/"))
        if not os.path.isfile(path): self.send_response(404); self.send_header("Content-Length", "0"); self.end_headers(); return
        data = open(path, "rb").read(); m = re.match(r"bytes=(\d+)-", self.headers.get("Range", "")); start = int(m[1]) if m else 0
        self.send_response(206 if m else 200); self.send_header("Content-Length", str(len(data) - start)); self.end_headers()
        body = data[start:]
        if first: first = False; body = body[:len(body) // 2]; self.close_connection = True
        self.wfile.write(body)
s = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H); open(port_file, "w").write(str(s.server_port)); s.serve_forever()
