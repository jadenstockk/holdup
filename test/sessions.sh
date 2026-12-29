#!/bin/bash
# What went wrong in real use: broken grants, lost minutes, lockouts and piles of popups.
. "$(dirname "$0")/lib.sh"
python3 - $T/base/config.json <<'P'
import json,sys
p=sys.argv[1]; c=json.load(open(p)); r=c["resources"]
r[1]["apps"]=["com.anthropic.claudefordesktop"]; r.append({"id":"ai","name":"AI chat","websites":["claude.ai"]})
c["modes"][1].update(on=True,start="21:00",end="22:30"); json.dump(c,open(p,"w"))
P
# A pretend Claude app inside the test folder. The real one is out of reach: see --apps-in.
A="$T/bin/Fake.app/Contents"; mkdir -p "$A/MacOS"; printf 'import Darwin\nsleep(60)' > $T/f.swift; swiftc $T/f.swift -o "$A/MacOS/fake"; /usr/libexec/PlistBuddy -c 'Add CFBundleIdentifier string com.anthropic.claudefordesktop' "$A/Info.plist" >/dev/null
count(){ grep -c "notice:" $T/log; }
st(){ q '{"cmd":"status"}'; }
used(){ st | grep -o '"used":[0-9]*' | cut -d: -f2; }
start 2026-12-28T19:05:00Z
ok 'wind-down: the AI site is blocked' 'grep -q claude.ai $T/hosts'
ai grant "Fix it." shop,projects 10 urgent_fix; R=$(q "$SAY"); ok 'one grant opens everything the job needs' 'open_ && ls $H/other >/dev/null 2>&1'
"$A/MacOS/fake" & P=$!; sleep 4; ok 'the allowed app stays open' 'kill -0 $P 2>/dev/null'
ok 'an allowed app gets the website it runs on' '! grep -q claude.ai $T/hosts && grep -q reddit.com $T/hosts'
R=$(q "$SAY"); ok 'more time adds to the session, up to its limit' '[[ $R == *"\"minutes\":5"* && $(used) = 15 ]]'
q '{"cmd":"done"}' >/dev/null; sleep 4; ok 'and closes with the session' '! kill -0 $P 2>/dev/null'; ok 'closing returns every unused minute' '[ $(used) -le 1 ]'
ai deny "Not now." "" 0 fun; R=$(q "$SAY"); ok 'an unanswered follow-up does not block asking' '[[ $R == *"Not now"* ]]'
U='{"urgent":true,'"${SAY#\{}"
ai grant "Go." shop 60 urgent_fix; R=$(q "$SAY"); ok 'normal requests wait after a no' '[[ $R == *"ask again at"* ]]'
R=$(q "$U"); ok 'urgent works during the wait, from its own minutes' '[[ $R == *"\"minutes\":15"* && $R == *"\"urgentLeft\":0"* ]] && open_ && grep -q "MARKED THIS AS URGENT" $T/last.json'
R=$(q "$U"); ok 'urgent minutes run out' '[[ $R == *"urgent fixes are used up"* ]]'
q '{"cmd":"done"}' >/dev/null; ai grant "Sure." fun 10 fun; R=$(q "$U"); ok 'urgent is refused when nothing is broken' '[[ $R == *"\"decision\":\"deny\""* ]] && grep -q reddit.com $T/hosts'
R=$(q "$U"); ok 'and then has a short wait of its own' '[[ $R == *"another urgent request at"* ]]'
stop; python3 - $T/base/state.json <<'P'
import json,sys,datetime
p=sys.argv[1]; s=json.load(open(p)); t=datetime.datetime(2026,12,28,20,30,tzinfo=datetime.timezone.utc).timestamp()   # bedtime starts
s.update(cooldownUntil=0,followUp=None,grants=[dict(resources=["shop"],reason="x",kind="normal",warned=False,**{"from":t-300,"until":t+300})]); json.dump(s,open(p,"w"))
P
start 2026-12-28T20:29:57Z; sleep 6; ok 'a session survives the change to bedtime' 'open_ && [[ $(st) == *"\"name\":\"Bedtime\""* ]]'
N=$(count); stop; start 2026-12-28T20:31:00Z; sleep 4; ok 'a restart repeats nothing' '[ $(count) = $N ]'
stop; echo '{"broken' > $T/base/state.json; start 2026-12-29T04:01:00Z; sleep 1; ok 'a damaged state file still unlocks folders' 'open_ && ls $H/other >/dev/null 2>&1'
stop; start 2026-12-28T20:36:00Z; ok 'locked again' '! open_'; stop; python3 - $T/base/state.json <<'P'
import json,sys
p=sys.argv[1]; s=json.load(open(p)); json.dump({"folders":s["folders"],"adminSuspended":s["adminSuspended"],"grants":[{"resource":"old format"}]},open(p,"w"))
P
start 2026-12-29T04:01:00Z; ok 'state from an older version still unlocks folders' 'open_'
DONE=1
