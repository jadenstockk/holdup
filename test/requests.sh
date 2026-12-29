#!/bin/bash
. "$(dirname "$0")/lib.sh"
start 2026-12-28T08:00:00Z
ok 'uni hours: everything blocked, admin suspended' '! open_ && ! ls $H/other >/dev/null 2>&1 && grep -q reddit.com $T/hosts && ! grep -q $USER $T/admins'
ai ask "Who is affected?" "" 0 urgent_fix; R=$(q "$SAY"); ok 'AI can ask first; nothing opens' '[[ $R == *"Who is affected"* ]] && ! open_'
ok 'AI sees calendar, reminders and allowance' 'grep -q "PHYS exam" $T/last.json && grep -q "OVERDUE" $T/last.json && grep -q "60 of 60" $T/last.json'
ai grant "Go fix it." shop 999 urgent_fix; R=$(q "$SAY"); ok '999 minutes is cut to 25' '[[ $R == *"\"minutes\":25"* ]]'
ok 'only that one opens' 'open_ && ! ls $H/other >/dev/null 2>&1 && grep -q reddit.com $T/hosts'
ok 'conversation history is sent' 'grep -q "Who is affected" $T/last.json'
cp /bin/sleep $T/bin/fakeai 2>/dev/null; echo 'import Darwin
sleep(60)' > $T/f.swift; swiftc $T/f.swift -o $T/bin/fakeai; mkdir -p $T/real; cp $T/bin/fakeai $T/real/; $T/real/fakeai & P2=$!; $T/bin/fakeai & P=$!; sleep 4; ok 'shared AI tool stays open with the grant' 'kill -0 $P 2>/dev/null'
R=$(q '{"cmd":"done"}'); sleep 4; ok 'done: locked again, minutes returned' '! open_ && [[ $R == *"\"used\":1"* || $R == *"\"used\":0"* ]]'; ok 'AI tool closed after' '! kill -0 $P 2>/dev/null'; ok 'the same tool outside the test folder is never touched' 'kill -0 $P2 2>/dev/null'; kill $P2
q '{"cmd":"followup","answer":"yes"}' >/dev/null
ai grant "ok" everything 10 fun; R=$(q "$SAY"); ok 'unknown resource is not granted' '[[ $R == *"\"decision\":\"ask\""* ]] && ! open_'
ai deny "Not now." fun 0 fun; q "$SAY" >/dev/null; R=$(q "$SAY"); ok 'wait after a no' '[[ $R == *"ask again at"* ]]'
R=$(q '{"cmd":"emergency","resource":"email","text":"need the ticket"}'); ok 'emergency pass works without AI' '[[ $R == *"\"emergencyUsed\":true"* ]] && ! grep -q mail.google.com $T/hosts'
R=$(q '{"cmd":"emergency","resource":"email","text":"again"}'); ok 'only one a day' '[[ $R == *"pass is used"* ]]'
stop; python3 -c "import json;p='$T/base/state.json';s=json.load(open(p));s['grants']=[dict(resources=['shop'],reason='x',kind='normal',warned=False,wrapUp='Push it, then close the editor.',**{'from':1798445280,'until':1798446604})];s['followUp']=None;json.dump(s,open(p,'w'))"; start 2026-12-28T08:28:00Z
ok 'popup near the end, by name, about the task' 'grep -q "notice: 2 minutes left, Sam | Push it" $T/log'; stop; start 2026-12-28T09:00:00Z; ok 'emergency expired after a restart' 'grep -q mail.google.com $T/hosts'; q '{"cmd":"followup","answer":"no"}' >/dev/null
printf FAIL > $T/answer; R=$(q "$SAY"); ok 'AI down: stays locked, clear error' '[[ $R == *"OpenRouter said no"* ]] && ! open_'
printf 'garbage' > $T/answer; R=$(q "$SAY"); ok 'nonsense answer: stays locked' '[[ $R == *"make sense"* ]] && ! open_'
ai ask "Why?" "" 0 fun; for i in 1 2 3 4 5; do R=$(q "$SAY"); done; ok 'endless questions end in a no' '[[ $R == *"\"decision\":\"deny\""* ]]'
stop; python3 -c "import json;p='$T/base/state.json';s=json.load(open(p));s['usedMinutes']=57;s['cooldownUntil']=0;json.dump(s,open(p,'w'))"; start 2026-12-28T10:00:00Z
ai grant "ok" email 20 email; R=$(q "$SAY"); ok 'last minutes: 20 is cut to 3' '[[ $R == *"\"minutes\":3"* ]]'; q '{"cmd":"done"}' >/dev/null
export NO_COLOR=1; ./holdup --socket $T/s --now 2026-12-28T10:00:00Z log > $T/ui; ok 'log and patterns render' 'grep -q "urgent fix" $T/ui && grep -q "1 of 2" $T/ui'; 
DONE=1
