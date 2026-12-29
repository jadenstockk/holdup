#!/bin/bash
# End-to-end test with a mock AI, a fake app list and temporary folders. Changes nothing real.
cd "$(dirname "$0")/.."; ROOT=$PWD; T=$(mktemp -d /private/tmp/hu.XXXX); H=$(mktemp -d ~/holdup-test-XXXX); mkdir -p $T/base "$T/bin" $H/shop $H/other; echo hi > $H/shop/f
cp /etc/hosts $T/hosts; echo "root nobody $USER" > $T/admins; echo sk-or-test > $T/base/openrouter.key
# Settings come from the real setup questions, answered by script.
printf '%s\n' Sam "I test things" "08:00-16:00 mon" now off "22:30-06:00 daily" now 1,4 "$H/shop, $H/*" | NO_COLOR=1 ./holdup setup $T/base/config.json > $T/setup || { cat $T/setup; exit 1; }
python3 - $T $H <<'P'
import json,sys
T,H=sys.argv[1:]; p=T+"/base/config.json"; c=json.load(open(p)); r=c["resources"]
assert [x["id"] for x in r]==["social","email","projects"] and [m["end"] for m in c["modes"]]==["16:00","22:30","06:00"] and c["firstName"]=="Sam", c
c["resources"]=[{"id":"email","name":"Email","websites":["mail.google.com"]},{"id":"shop","name":"Shop","commands":["fakeai"],"folders":[H+"/shop"]},{"id":"projects","name":"Projects","commands":["fakeai"],"folders":[H+"/*"]},{"id":"fun","name":"Fun","websites":["reddit.com"]}]
c["modes"][1]["block"]=["*"]; json.dump(c,open(p,"w"))
P
cat > $T/ai.py <<'P'
import http.server,json,sys
T=sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(*a): pass
    def do_POST(s):
        b=json.loads(s.rfile.read(int(s.headers["content-length"]))); json.dump(b,open(T+"/last.json","w"))
        m=open(T+"/answer").read(); code=500 if m=="FAIL" else 200
        o=json.dumps({"error":{"message":"down"}} if code==500 else {"choices":[{"message":{"content":m}}]}).encode()
        s.send_response(code); s.end_headers(); s.wfile.write(o)
v=http.server.HTTPServer(("127.0.0.1",0),H); open(T+"/port","w").write(str(v.server_port)); v.serve_forever()
P
python3 $T/ai.py $T & AI=$!; while [ ! -s $T/port ]; do sleep 0.1; done
start(){ ./holdup --base $T/base --socket $T/s --hosts $T/hosts --admin-file $T/admins --ai-url http://127.0.0.1:$(cat $T/port)/ --now "$1" run >> $T/log 2>&1 & D=$!; for i in $(seq 40); do [ -S $T/s ] && break; sleep 0.1; done; sleep 0.5; }
stop(){ kill $D; wait $D 2>/dev/null; rm -f $T/s; }
q(){ python3 - $T/s "$1" <<'P'
import socket,sys
s=socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); s.sendall(sys.argv[2].encode()+b"\n"); o=b""
while not o.endswith(b"\n"):
    d=s.recv(65536)
    if not d: break
    o+=d
print(o.decode())
P
}
ai(){ printf '{"decision":"%s","message":"%s","resource":"%s","minutes":%s,"category":"%s","wrapUp":"Push it, then close the editor."}' "$1" "$2" "$3" "$4" "$5" > $T/answer; }
ok(){ if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; BAD=1; fi; }
open_(){ cat $H/shop/f >/dev/null 2>&1; }
SAY='{"cmd":"say","text":"checkout is down","facts":{"events":[{"title":"PHYS exam","start":1798542000,"end":1798545600,"allDay":false,"list":"Uni"}],"reminders":[{"title":"Essay 2","allDay":true,"list":"Uni","start":1798300000}]}}'
start 2026-12-28T08:00:00Z
ok 'uni hours: everything blocked, admin suspended' '! open_ && ! ls $H/other >/dev/null 2>&1 && grep -q reddit.com $T/hosts && ! grep -q $USER $T/admins'
ai ask "Who is affected?" "" 0 urgent_fix; R=$(q "$SAY"); ok 'AI can ask first; nothing opens' '[[ $R == *"Who is affected"* ]] && ! open_'
ok 'AI sees calendar, reminders and allowance' 'grep -q "PHYS exam" $T/last.json && grep -q "OVERDUE" $T/last.json && grep -q "60 of 60" $T/last.json'
ai grant "Go fix it." shop 999 urgent_fix; R=$(q "$SAY"); ok '999 minutes is cut to 25' '[[ $R == *"\"minutes\":25"* ]]'
ok 'only that one opens' 'open_ && ! ls $H/other >/dev/null 2>&1 && grep -q reddit.com $T/hosts'
ok 'conversation history is sent' 'grep -q "Who is affected" $T/last.json'
cp /bin/sleep $T/bin/fakeai 2>/dev/null; echo 'import Darwin
sleep(60)' > $T/f.swift; swiftc $T/f.swift -o $T/bin/fakeai; $T/bin/fakeai & P=$!; sleep 4; ok 'shared AI tool stays open with the grant' 'kill -0 $P 2>/dev/null'
R=$(q '{"cmd":"done"}'); sleep 4; ok 'done: locked again, minutes returned' '! open_ && [[ $R == *"\"used\":1"* || $R == *"\"used\":0"* ]]'; ok 'AI tool closed after' '! kill -0 $P 2>/dev/null'
R=$(q "$SAY"); ok 'must say how it went first' '[[ $R == *"last session"* ]]'; q '{"cmd":"followup","answer":"yes"}' >/dev/null
ai grant "ok" everything 10 fun; R=$(q "$SAY"); ok 'unknown resource is not granted' '[[ $R == *"\"decision\":\"ask\""* ]] && ! open_'
ai deny "Not now." fun 0 fun; q "$SAY" >/dev/null; R=$(q "$SAY"); ok 'wait after a no' '[[ $R == *"ask again at"* ]]'
R=$(q '{"cmd":"emergency","resource":"email","text":"need the ticket"}'); ok 'emergency pass works without AI' '[[ $R == *"\"emergencyUsed\":true"* ]] && ! grep -q mail.google.com $T/hosts'
R=$(q '{"cmd":"emergency","resource":"email","text":"again"}'); ok 'only one a day' '[[ $R == *"pass is used"* ]]'
stop; python3 -c "import json;p='$T/base/state.json';s=json.load(open(p));s['grants']=[dict(resource='shop',reason='x',emergency=False,warned=False,wrapUp='Push it, then close the editor.',**{'from':1798445280,'until':1798446604})];s['followUp']=None;json.dump(s,open(p,'w'))"; start 2026-12-28T08:28:00Z
ok 'popup near the end, by name, about the task' 'grep -q "popup: 2 minutes left, Sam | Push it" $T/log'; stop; start 2026-12-28T09:00:00Z; ok 'emergency expired after a restart' 'grep -q mail.google.com $T/hosts'; q '{"cmd":"followup","answer":"no"}' >/dev/null
printf FAIL > $T/answer; R=$(q "$SAY"); ok 'AI down: stays locked, clear error' '[[ $R == *"OpenRouter said no"* ]] && ! open_'
printf 'garbage' > $T/answer; R=$(q "$SAY"); ok 'nonsense answer: stays locked' '[[ $R == *"make sense"* ]] && ! open_'
ai ask "Why?" "" 0 fun; for i in 1 2 3 4 5; do R=$(q "$SAY"); done; ok 'endless questions end in a no' '[[ $R == *"\"decision\":\"deny\""* ]]'
stop; python3 -c "import json;p='$T/base/state.json';s=json.load(open(p));s['usedMinutes']=57;s['cooldownUntil']=0;json.dump(s,open(p,'w'))"; start 2026-12-28T10:00:00Z
ai grant "ok" email 20 email; R=$(q "$SAY"); ok 'last minutes: 20 is cut to 3' '[[ $R == *"\"minutes\":3"* ]]'; q '{"cmd":"done"}' >/dev/null
export NO_COLOR=1; ./holdup --socket $T/s --now 2026-12-28T10:00:00Z log > $T/ui; ok 'log and patterns render' 'grep -q "urgent fix" $T/ui && grep -q "1 of 2" $T/ui'; 
stop; start 2026-12-28T14:30:00Z; ok 'after hours: all open, admin back' 'open_ && ls $H/other >/dev/null && cmp -s $T/hosts /etc/hosts && grep -q $USER $T/admins'
cmd(){ ./holdup --socket $T/s "$@" 2>&1; }
ok 'only an administrator can approve a break' '[[ $(q "{\"cmd\":\"pause\",\"minutes\":30}") == *"Only an administrator"* ]]'
ok 'settings: free to change now' '[[ $(cmd set gym 17:30-18:30 tue,thu) == *gym* ]]'
ok 'settings: allow and rules' '[[ $(cmd allow bedtime email) == *"blocks shop, projects, fun"* ]] && [[ $(cmd rules gym "No screens") == *gym* ]]'
ok 'settings: bad input refused' '[[ $(cmd set gym 25:00-26:00) == *"bad time"* && $(cmd block bedtime nope) == *Nothing* ]]'
cmd config > $T/mine.json; ok 'settings: save and apply a file' '[[ $(cmd apply $T/mine.json) == *Bedtime* || $(cmd modes) == *bedtime* ]]'; cmd remove gym >/dev/null
printf "I study.\nI get distracted.\n" > $T/me.txt; ok 'about: several lines from a file' 'cmd about $T/me.txt >/dev/null; [[ $(cmd about) == *"I study."*"I get distracted."* ]]'
stop; start 2026-12-28T19:45:00Z; ok 'settings lock before bedtime' '[[ $(cmd set bedtime 23:59-06:00) == *"settings lock 60 minutes before"* ]] && open_'
ok 'reminder before bedtime' 'grep -q "popup: Bedtime in 45 minutes" $T/log'
stop; start 2026-12-28T20:31:00Z; ok 'bedtime: blocked, but email allowed' '! open_ && grep -q reddit.com $T/hosts && ! grep -q mail.google.com $T/hosts'
ok 'bedtime: settings locked' '[[ $(cmd off bedtime) == *"locked during Bedtime"* ]]'
q '{"cmd":"followup","answer":"yes"}' >/dev/null; ai grant "Quickly then." shop 60 urgent_fix; R=$(q "$SAY"); ok 'bedtime: own limit of 10 minutes' '[[ $R == *"\"minutes\":10"* ]]'; ok 'AI gets the bedtime rules' 'grep -q "asleep earlier" $T/last.json && ! grep -q "coursework come first" $T/last.json'
ai grant "ok" email 5 email; q '{"cmd":"done"}' >/dev/null; q '{"cmd":"followup","answer":"yes"}' >/dev/null; q '{"cmd":"emergency","resource":"fun","text":"x"}' >/dev/null
stop; start 2026-12-28T22:30:00Z; ok 'after midnight: still blocked, pass not renewed' '! open_ && [[ $(q "{\"cmd\":\"emergency\",\"resource\":\"fun\",\"text\":\"x\"}") == *"pass is used"* ]]'
stop; start 2026-12-29T04:01:00Z; ok '06:01: open again' 'open_ && ! grep -q Holdup $T/hosts'
stop; ./holdup --base $T/base --hosts $T/hosts --admin-file $T/admins release >/dev/null; ok 'uninstall leaves nothing locked' 'open_ && cmp -s $T/hosts /etc/hosts'
kill $AI $P 2>/dev/null; [ -n "$BAD" ] && tail -40 $T/log; rm -rf $H $T; [ -z "$BAD" ] && echo ALL PASSED
