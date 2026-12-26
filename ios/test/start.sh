#!/bin/bash
# Prøvestarter appen på en simuleret iPhone: bliver den åben, og vises siden?
# Brug: start.sh <mappe med repoet> <navn>. Skriver billede, resultat og evt. nedbrudsrapport til test-ud/.
set -o pipefail
[ "$KUN" = podcast ] && PODCAST=${PODCAST:-The Daily}
HER=$(cd "$(dirname "$0")" && pwd); REPO=$1; NAVN=$2; UD=$PWD/test-ud; mkdir -p "$UD"
cd "$REPO/ios" && mkdir -p web && cp ../*.html ../sw.js ../*.webmanifest ../*.png web/ && cp -R ../icons web/; echo '{"prøve":1}' > web/mine-tal.json
A=MinMusik/Assets.xcassets/AppIcon.appiconset; mkdir -p $A; sips -s format png -z 1024 1024 ikon-1024.png --out $A/icon.png >/dev/null
echo '{"info":{"author":"xcode","version":1}}' > MinMusik/Assets.xcassets/Contents.json
echo '{"images":[{"filename":"icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > $A/Contents.json
xcodegen generate -q
xcodebuild -project MinMusik.xcodeproj -scheme MinMusik -configuration Release -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath sim MARKETING_VERSION=1.0 CURRENT_PROJECT_VERSION=1 CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- build 2>&1 | tail -15 || exit 1
APP=sim/Build/Products/Release-iphonesimulator/Musik.app; ID=dk.drisko20.minmusik
xcrun simctl uninstall booted $ID 2>/dev/null
xcrun simctl install booted $APP
date > /tmp/start-$NAVN; xcrun simctl launch booted $ID; sleep 15
xcrun simctl spawn booted log show --last 40s --style compact --predicate 'process == "Musik" AND messageType >= 16' 2>/dev/null | tail -15 | cut -c1-400 | tee "$UD/$NAVN-log.txt"
# Fem kolde starter mere, med appens egne ord, hvis den lukker sig selv
for i in 1 2 3 4 5; do xcrun simctl terminate booted $ID 2>/dev/null; sleep 1; xcrun simctl launch --console-pty booted $ID > /tmp/kons-$i.txt 2>&1 & K=$!; sleep 6
  { echo "start $i: $(L=$(xcrun simctl spawn booted launchctl list); [[ $L == *"$ID"* ]] && echo åben || echo LUKKET)"; grep -iE "^BG:|terminating|reason|assert|must be|already" /tmp/kons-$i.txt | cut -c1-500; } | tee -a "$UD/$NAVN-starter.txt"; kill $K 2>/dev/null; done
xcrun simctl terminate booted $ID 2>/dev/null; sleep 1; xcrun simctl launch booted $ID; sleep 4
# v99: angreb udefra. Macen og den simulerede iPhone deler "localhost", så det her er som en anden app på telefonen
B=http://localhost:51707; proev() { local n=$1 vil=$2; shift 2; local f; f=$(curl -s -m 15 -o /tmp/svar -D /tmp/hoved -w '%{http_code}' "$@"); [ "$f" = "$vil" ] && echo "OK   $n ($f)" || echo "FEJL $n: $f, skulle være $vil"; }
{ echo "== sikkerhed"; proev "forsiden" 200 $B/; proev "falsk adresse" 403 -H 'Host: ond.dk' $B/; proev "falsk adresse med port" 403 -H 'Host: ond.dk:51707' "$B/p/feed?u=https%3A%2F%2Fgithub.com"
  proev "egne tal uden nøgle" 404 $B/mine-tal.json; proev "egne tal med gammel nøgle" 404 -H 'X-Musik: 1' $B/mine-tal.json; proev "store bogstaver" 404 $B/MINE-tal.json; proev "omvej" 404 --path-as-is "$B/icons/../mine-tal.json"; proev "kodet omvej" 404 --path-as-is "$B/%6dine-tal.json"
  proev "uden for mappen" 404 --path-as-is "$B/../Info.plist"; proev "kodet uden for mappen" 404 --path-as-is "$B/%2e%2e/Info.plist"
  for q in "hent?u=https%3A%2F%2Fa.dk%2Fa&a=start" "hent?u=x&a=log" "lyd?a=stand"; do proev "$q uden nøgle" 403 "$B/p/$q"; proev "$q gammel nøgle" 403 -H 'X-Musik: 1' "$B/p/$q"; done
  proev "læg en sang ind" 403 -X POST -H 'X-Musik: 1' -d abc "$B/p/lyd?u=x"; proev "sende til siden" 405 -X POST -d abc $B/
  for u in http%3A%2F%2F192.168.1.1%2F http%3A%2F%2F127.0.0.1%3A51707%2F http%3A%2F%2Flocalhost%3A51707%2Fmine-tal.json http%3A%2F%2Frouter.local%2F http%3A%2F%2F%5B%3A%3A1%5D%2F file%3A%2F%2F%2Fetc%2Fpasswd https%3A%2F%2Fa%3Ab%40github.com%2F; do for k in feed img audio; do proev "$k $u" 400 "$B/p/$k?u=$u"; done; done
  G="$B/p/feed?u=https%3A%2F%2Fgithub.com%2F"; proev "åbnet som side" 403 -H 'Sec-Fetch-Mode: navigate' "$G"; proev "fra en anden side" 403 -H 'Sec-Fetch-Site: cross-site' "$G"; proev "hjemmeside som liste" 200 "$G"
  grep -qi '^content-type: text/plain' /tmp/hoved && grep -qi "^content-security-policy: default-src 'none'; sandbox" /tmp/hoved && echo "OK   kan aldrig køre som side" || { echo "FEJL kan vises som side"; cat /tmp/hoved; }
  for k in feed audio; do F=$(curl -s -m 25 -o /tmp/svar -w '%{http_code}' "$B/p/$k?u=https%3A%2F%2Fhttpbin.org%2Fredirect-to%3Furl%3Dhttp%253A%252F%252Flocalhost%253A51707%252F"); grep -q "APP_VERSION" /tmp/svar && echo "FEJL $k: omvej til telefonen slap igennem" || echo "OK   $k: omvej til telefonen ($F)"; done
  proev "hjemmeside som billede" 415 "$B/p/img?u=https%3A%2F%2Fgithub.com%2F"; } 2>&1 | tee "$UD/$NAVN-sikkerhed.txt"
# Valgfrit: PODCAST="navn" – hent søgning, feed og billede gennem appen, som siden gør
if [ -n "$PODCAST" ]; then python3 "$HER/podcast.py" "$PODCAST" > "$UD/$NAVN-podcast.txt" 2>&1; cat "$UD/$NAVN-podcast.txt"; fi
if [ -n "$PODCAST" ] && [ -f "$HER/side.js" ]; then
  T=/tmp/side-$NAVN.js; { python3 -c "import json,sys;print('const PODCAST='+json.dumps(sys.argv[1])+';')" "$PODCAST"; cat "$HER/side.js"; } > $T; rm -f $T.svar
  xcrun simctl terminate booted $ID; SIMCTL_CHILD_MUSIK_TEST=$T xcrun simctl launch booted $ID
  : > "$UD/$NAVN-hukommelse.txt"; T0=$(date +%s)   # rigtig hukommelse (footprint) for appens processer
  for i in $(seq 1 150); do [ -f $T.svar ] && break; echo "$(($(date +%s)-T0))s $(top -l 1 -o mem -n 25 -stats command,mem | grep -E 'WebKit|Musik' | awk '{printf "%s=%s ", $1, $NF}')" >> "$UD/$NAVN-hukommelse.txt"; sleep 0.5; done
  { echo "== inde i appen"; cat $T.svar 2>/dev/null || echo "FEJL intet svar"; } | tee "$UD/$NAVN-side.txt"
  xcrun simctl io booted screenshot "$UD/$NAVN-podcasts.png"
  # Hentning med appen i baggrunden: sæt i gang, skift til en anden app, se om filerne bliver færdige, åbn igen
  koer() { rm -f $T.svar; cp "$HER/$1" $T; xcrun simctl terminate booted $ID 2>/dev/null; SIMCTL_CHILD_MUSIK_TEST=$T xcrun simctl launch booted $ID; for i in $(seq 1 $2); do [ -f $T.svar ] && break; sleep 0.5; done; cat $T.svar 2>/dev/null || echo "FEJL intet svar"; }
  D=$(xcrun simctl get_app_container booted $ID data)/Library/"Application Support"/afsnit
  { echo "== i baggrunden"; koer side2.js 60; xcrun simctl launch booted com.apple.Preferences >/dev/null; echo "lige efter skift: $(ls "$D" | wc -l) færdige"
    for i in $(seq 1 12); do sleep 5; N=$(ls "$D" | wc -l); echo "  $((i*5)) s i baggrunden: $((N)) færdige"; [ $N -ge 4 ] && break; done; ls -la "$D"
    koer side3.js 300; echo "filer tilbage i mappen: $(ls "$D" | wc -l)"; } 2>&1 | tee -a "$UD/$NAVN-side.txt"
fi
# v89: en nat i dvale (serveren lukket, uden at appen ved det) og opdagelse af nye afsnit
if [ -f "$HER/soevn.js" ] && { [ -z "$KUN" ] || [ "$KUN" = soevn ]; }; then
  T=/tmp/soevn-$NAVN.js; cp "$HER/soevn.js" $T; rm -f $T.svar; xcrun simctl terminate booted $ID 2>/dev/null
  SIMCTL_CHILD_MUSIK_TEST=$T xcrun simctl launch booted $ID; for i in $(seq 1 160); do [ -f $T.svar ] && break; sleep 0.5; done
  { echo "== efter dvale"; cat $T.svar 2>/dev/null || echo "FEJL intet svar"; } | tee "$UD/$NAVN-soevn.txt"
fi
# v98: iPhones egen afspiller, også i baggrunden og efter at appen har været lukket
if [ -f "$HER/spiller.js" ] && { [ -z "$KUN" ] || [ "$KUN" = spiller ]; }; then
  T=/tmp/spiller.js; cp "$HER/spiller.js" $T; rm -f $T.svar $T.trin; xcrun simctl terminate booted $ID 2>/dev/null; sleep 1
  SIMCTL_CHILD_MUSIK_TEST=$T xcrun simctl launch booted $ID; for i in $(seq 1 90); do grep -q "BAGGRUND" $T.trin 2>/dev/null && break; [ -f $T.svar ] && break; sleep 0.5; done
  [ -f $T.trin ] && { xcrun simctl launch booted com.apple.Preferences >/dev/null; sleep 34; }; xcrun simctl launch booted $ID >/dev/null; for i in $(seq 1 20); do [ -f $T.svar ] && break; sleep 0.5; done
  # svarer appen ikke: hvor står den?
  [ -f $T.svar ] || { xcrun simctl io booted screenshot "$UD/$NAVN-spiller.png"; P=$(pgrep -f 'Musik.app/Musik' | head -1); sample $P 2 -file "$UD/$NAVN-spiller-sample.log" >/dev/null 2>&1; sed -n '/Call graph/,/Total number/p' "$UD/$NAVN-spiller-sample.log" | head -60 | cut -c1-170 > "$UD/$NAVN-hovedspor.txt"; }
  { echo "== spiller"; cat $T.trin; cat $T.svar 2>/dev/null || echo "FEJL intet svar"; echo; } | tee "$UD/$NAVN-spiller.txt"
  xcrun simctl terminate booted $ID; sleep 1; rm -f /tmp/spil.svar; SIMCTL_CHILD_MUSIK_SPIL=1 xcrun simctl launch booted $ID; for i in $(seq 1 30); do [ -f /tmp/spil.svar ] && break; sleep 0.5; done
  { echo "play udefra, lige efter at appen var lukket:"; cat /tmp/spil.svar 2>/dev/null || echo "FEJL intet svar"; echo; } | tee -a "$UD/$NAVN-spiller.txt"
fi
# v94: widgets
if [ -f "$HER/widget.js" ] && { [ -z "$KUN" ] || [ "$KUN" = widget ]; }; then
  T=/tmp/widget-$NAVN.js; cp "$HER/widget.js" $T; rm -f $T.svar /tmp/knap.svar; xcrun simctl terminate booted $ID 2>/dev/null
  SIMCTL_CHILD_MUSIK_TEST=$T xcrun simctl launch booted $ID; for i in $(seq 1 100); do [ -f $T.svar ] && break; sleep 0.5; done
  { echo "== widgets"; cat $T.svar 2>/dev/null || echo "FEJL intet svar"; echo; echo "kendt af iPhone:"; xcrun simctl spawn booted pluginkit -m -p com.apple.widgetkit-extension 2>&1 | grep -i minmusik || echo "FEJL widget ikke fundet"
    G=$(xcrun simctl get_app_container booted $ID groups | awk '/deling/{print $2}'); echo "lager:"; ls -la "$G"; head -c 900 "$G/stand.json"; echo
    find $APP -name "*.appintents" -o -name "extract.actionsdata" | head
    xcrun simctl terminate booted $ID; sleep 1; SIMCTL_CHILD_MUSIK_KNAP=mix xcrun simctl launch booted $ID; for i in $(seq 1 60); do [ -f /tmp/knap.svar ] && break; sleep 0.5; done
    echo "knap uden vindue:"; cat /tmp/knap.svar 2>/dev/null || echo "FEJL intet svar"; echo; } 2>&1 | tee "$UD/$NAVN-widget.txt"
  xcrun simctl terminate booted $ID; sleep 1; SIMCTL_CHILD_MUSIK_WIDGETS=1 xcrun simctl launch booted $ID; sleep 4; xcrun simctl io booted screenshot "$UD/$NAVN-widgets.png"
fi
# v90: YouTube med rigtig forbindelse
if [ -f "$HER/youtube.js" ] && { [ -z "$KUN" ] || [ "$KUN" = youtube ]; }; then
  for HVAD in yt stum lyd; do
    T=/tmp/youtube-$NAVN-$HVAD.js; { echo "const HVAD='$HVAD';"; cat "$HER/youtube.js"; } > $T; rm -f $T.svar $T.trin; xcrun simctl terminate booted $ID 2>/dev/null
    SIMCTL_CHILD_MUSIK_TEST=$T xcrun simctl launch booted $ID; SIDST=0; STILLE=0
    for i in $(seq 1 100); do [ -f $T.svar ] && break; sleep 1; N=$(cat $T.trin 2>/dev/null | wc -l); if [ $N = $SIDST ]; then STILLE=$((STILLE+1)); else STILLE=0; SIDST=$N; fi
      if [ $STILLE = 14 ]; then   # siden er gået i stå: hvor?
        xcrun simctl io booted screenshot "$UD/$NAVN-$HVAD-stop.png"
        for P in $(pgrep -f 'WebKit.WebContent|WebKit.GPU|Musik.app/Musik'); do sample $P 2 -file "$UD/$NAVN-$HVAD-sample-$P.txt" >/dev/null 2>&1 & done; wait
        ps -Ao pid,%cpu,rss,command -r | head -12 | cut -c1-160 > "$UD/$NAVN-$HVAD-ps.txt"; break
      fi; done
    { echo "== youtube: $HVAD"; cat $T.svar 2>/dev/null || { cat $T.trin; echo "FEJL gik i stå (trin ovenfor)"; }; } | tee -a "$UD/$NAVN-youtube.txt"
  done
fi
L=$(xcrun simctl spawn booted launchctl list)   # hele listen først: grep -q + pipefail gav falsk "LUKKET"
if [[ $L == *"$ID"* ]]; then R=ÅBEN; else R=LUKKET; fi
xcrun simctl io booted screenshot "$UD/$NAVN.png"
find ~/Library/Logs/DiagnosticReports -name 'Musik*' -newer /tmp/start-$NAVN -exec cp {} "$UD/$NAVN.ips" \;
ls -la "$UD"; echo "RESULTAT $NAVN: $R" | tee -a "$UD/resultat.txt"
