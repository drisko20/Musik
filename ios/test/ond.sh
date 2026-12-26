#!/bin/bash
# v100: prøver omveje og cookies med egen server på Macen. ond.sh <app-id>
HER=$(cd "$(dirname "$0")" && pwd); K=$(mktemp -d); B=http://localhost:51707; O=https%3A%2F%2Fomvej.proeve.dk%2F
cat > $K/c.cnf <<C
[req]
distinguished_name=n
x509_extensions=v
prompt=no
[n]
CN=Proeve
[v]
subjectAltName=DNS:omvej.proeve.dk,IP:127.0.0.1
basicConstraints=critical,CA:TRUE
extendedKeyUsage=serverAuth
C
openssl req -x509 -newkey rsa:2048 -nodes -days 30 -sha256 -config $K/c.cnf -keyout $K/k.pem -out $K/c.pem 2>/dev/null
echo "127.0.0.1 omvej.proeve.dk" | sudo tee -a /etc/hosts >/dev/null; sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder
xcrun simctl keychain booted add-root-cert $K/c.pem
sudo python3 "$HER/ond.py" $K/c.pem $K/k.pem 443 > $K/log 2>&1 & sleep 3
echo "== omveje og cookies"; echo "serveren svarer: $(curl -sk -m 5 -o /dev/null -w '%{http_code} %{redirect_url}' https://omvej.proeve.dk/hjem)"; : > $K/x; sudo cp $K/log $K/foer
for k in feed audio; do
  for v in ok lovlig; do for n in 1 2; do F=$(curl -s -m 20 -o $K/s -w '%{http_code}' "$B/p/$k?u=$O$v"); done; [ "$F" = 200 ] && grep -q HEJHEJ $K/s && echo "OK   $k $v virker ($F)" || echo "FEJL $k $v ($F)"; done
  for v in hjem hjem2; do F=$(curl -s -m 20 -o $K/s -w '%{http_code}' "$B/p/$k?u=$O$v"); grep -qE "APP_VERSION|HEJ" $K/s && echo "FEJL $k $v slap igennem" || { [ "$F" = 302 ] && echo "OK   $k $v stoppet ($F)" || echo "FEJL $k $v uventet svar ($F)"; }; done
done
T=/tmp/ond.js; cp "$HER/ond.js" $T; rm -f $T.svar; xcrun simctl terminate booted $1; SIMCTL_CHILD_MUSIK_TEST=$T xcrun simctl launch booted $1; for i in $(seq 1 180); do [ -f $T.svar ] && break; sleep 0.5; done; cat $T.svar 2>/dev/null || echo "FEJL intet svar"; echo
echo "spørgsmål til serveren: $(wc -l < $K/log)"; grep -v "cookie: ingen" $K/log && echo "FEJL cookie sendt" || echo "OK   ingen cookies sendt"
sort $K/log | uniq -c
