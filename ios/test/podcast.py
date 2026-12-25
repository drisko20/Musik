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
    # Spoling: hvor hurtigt kommer lyden, når man springer midt ind i et afsnit, der ikke er hentet?
    a = re.search(r'<enclosure[^>]*url="([^"]+)"', t)
    if a:
        u = a.group(1).replace("&amp;", "&"); total = 0
        for r in ("bytes=0-1", "bytes=0-", "mid"):
            if r == "mid": r = "bytes=%d-" % (total // 2)
            s = time.time()
            try:
                x = urllib.request.urlopen(urllib.request.Request(app("audio", u), headers={"Range": r}), timeout=60)
                d = x.read(2 if r == "bytes=0-1" else 65536); cr = x.headers.get("Content-Range") or ""; total = int(cr.split("/")[-1]) if "/" in cr else total
                print("LYD", r, x.status, x.headers.get("Content-Type"), cr, len(d), "bytes efter %.2fs" % (time.time() - s)); x.close()
            except Exception as e: print("LYD", r, "fejl", e, "%.2fs" % (time.time() - s))
        s = time.time(); f1 = get(app("audio", u), 120); f2 = get(u, 120); print("HEL FIL ens:", f1[2] == f2[2], len(f1[2]), "%.1fs" % f1[4]); break
