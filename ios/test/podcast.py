# Prøver søgning, feed og billede gennem appens egen lille server og sammenligner med originalen.
import json, re, sys, time, urllib.parse, urllib.request
def get(u, t=40):
    s = time.time()
    try:
        r = urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent": "MinMusik/1.0 (podcast-afspiller)"}), timeout=t)
        d = r.read(); return r.status, r.headers, d, r.geturl(), time.time() - s
    except urllib.error.HTTPError as e: return e.code, e.headers, e.read(), u, time.time() - s
    except Exception as e: return 0, {}, str(e).encode(), u, time.time() - s
app = lambda k, u: "http://localhost:51707/p/%s?u=%s" % (k, urllib.parse.quote(u, safe=""))
def show(n, x): print(n, x[0], x[1].get("Content-Type"), len(x[2]), "bytes", "%.2fs" % x[4], x[3][:160], x[2][:60] if x[0] != 200 else "")
x = get(app("search", sys.argv[1])); show("SØG", x)
for p in json.loads(x[2] or b"{}").get("results", [])[:3]:
    print("==", p.get("collectionName"), p.get("feedUrl")); f = get(app("feed", p["feedUrl"])); show("FEED", f)
    t = f[2].decode("utf8", "replace"); head = t.split("<item", 1)[0]
    print("afsnit:", t.count("<item>") + t.count("<item "), re.findall(r"<itunes:image[^>]*>|<image>.*?</image>", head, re.S)[:3])
    m = re.search(r'<itunes:image[^>]*href="([^"]+)"', head)
    if m:
        u = m.group(1).replace("&amp;", "&"); show("ORIGINAL", get(u)); show("APP 1", get(app("img", u) + "&w=600")); show("APP 2", get(app("img", u) + "&w=600"))
