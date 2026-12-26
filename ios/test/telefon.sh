#!/bin/bash
# Starter en simuleret iPhone. Kommer den ikke op på fem minutter, prøves en med en anden iOS-version.
# På Intel-Macs prøves de ældste versioner først, for de nyeste er lavet til Apple-chip
mkdir -p test-ud; xcrun simctl list runtimes | tee test-ud/versioner.txt; uname -m
xcrun simctl list devices available -j | ARK=$(uname -m) python3 -c "
import json,os,re,sys
d=json.load(sys.stdin)['devices'];b={}
for r in d:
    m=re.search(r'iOS-(\d+)-(\d+)',r)
    if m and int(m[1])>=17:
        for x in d[r]:
            if re.fullmatch(r'iPhone \d+( Pro)?',x['name']):b[(int(m[1]),int(m[2]))]=(x['name'],x['udid'])
for v in sorted(b,reverse=os.environ['ARK']=='arm64')[:3]:print(b[v][1],'iOS',*v,b[v][0])" > /tmp/telefoner
cat /tmp/telefoner
while read -r U NAVN; do
  echo "$(date +%T) starter $NAVN"
  perl -e 'alarm 300; exec @ARGV' xcrun simctl boot "$U" </dev/null; perl -e 'alarm 300; exec @ARGV' xcrun simctl bootstatus "$U" -b </dev/null | tail -5
  if [ "${PIPESTATUS[0]}" = 0 ]; then echo "$(date +%T) klar: $NAVN" | tee test-ud/telefon.txt; exit 0; fi
  echo "$(date +%T) kom ikke op: $NAVN"; perl -e 'alarm 60; exec @ARGV' xcrun simctl shutdown "$U" </dev/null
done < /tmp/telefoner
exit 1
