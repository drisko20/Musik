# En ondsindet podcast-server til prøven: sender videre til telefonen selv og prøver at sætte en cookie
import http.server, ssl, sys
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(s):
        til = {"/hjem": "http://localhost:51707/", "/hjem2": "https://127.0.0.1/ok", "/lovlig": "https://omvej.proeve.dk/ok"}.get(s.path)
        print(s.path, "cookie:", s.headers.get("Cookie") or "ingen", flush=True)
        d = b"HEJ" * 1000
        s.send_response(302 if til else 200)
        if til: s.send_header("Location", til); d = b""
        s.send_header("Set-Cookie", "spor=123; Max-Age=99999; Path=/"); s.send_header("Content-Type", "audio/mpeg"); s.send_header("Content-Length", str(len(d))); s.end_headers(); s.wfile.write(d)
    def log_message(s, *a): pass
x = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); x.load_cert_chain(sys.argv[1], sys.argv[2])
v = http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[3])), H); v.socket = x.wrap_socket(v.socket, server_side=True); v.serve_forever()
