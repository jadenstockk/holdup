# Shared by the suites: a mock AI, a fake admin list and temporary folders. Changes nothing real.
export TZ=Etc/GMT-2   # the times below assume this, wherever you are
finish(){ [ -n "$DONE" ] || BAD=1; kill $D $AI $P 2>/dev/null; wait 2>/dev/null; [ -z "$BAD" ] || { echo "FAIL $(basename "$0")"; tail -30 $T/log; }; chmod -R u+rwx $H 2>/dev/null; rm -rf $H $T; [ -z "$BAD" ]; exit $?; }
cd "${REPO:-$(dirname "$0")/..}"; ROOT=$PWD; T=$(mktemp -d /private/tmp/hu.XXXX); H=$(mktemp -d ~/holdup-test-XXXX); trap finish EXIT; mkdir -p $T/base "$T/bin" $H/shop $H/other; echo hi > $H/shop/f
cp /etc/hosts $T/hosts; echo "root nobody $USER" > $T/admins; echo sk-or-test > $T/base/openrouter.key
# Settings come from the real setup questions, answered by script.
printf '%s\n' Sam "I test things" yes test/mock "08:00-16:00 mon" now off "22:30-06:00 daily" now 1,4 "$H/shop, $H/*" no | NO_COLOR=1 ./holdup setup $T/base/config.json > $T/setup || { cat $T/setup; exit 1; }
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
start(){ ./holdup --base $T/base --socket $T/s --hosts $T/hosts --admin-file $T/admins --apps-in $T/bin --thinker $T/think --ai-url http://127.0.0.1:$(cat $T/port)/ --now "$1" run >> $T/log 2>&1 & D=$!; for i in $(seq 40); do [ -S $T/s ] && break; sleep 0.1; done; sleep 0.5; }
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
# ai DECISION MESSAGE RESOURCES(comma separated) MINUTES CATEGORY: what the mock AI answers next
ai(){ local r=""; [ -z "$3" ] || r="\"${3//,/\",\"}\""; printf '{"decision":"%s","message":"%s","resources":[%s],"minutes":%s,"category":"%s","wrapUp":"Push it, then close the editor."}' "$1" "$2" "$r" "$4" "$5" > $T/answer; }
ok(){ if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; BAD=1; fi; }
open_(){ cat $H/shop/f >/dev/null 2>&1; }
SAY='{"cmd":"say","text":"checkout is down","facts":{"events":[{"title":"PHYS exam","start":1798542000,"end":1798545600,"allDay":false,"list":"Uni"}],"reminders":[{"title":"Essay 2","allDay":true,"list":"Uni","start":1798300000}]}}'
