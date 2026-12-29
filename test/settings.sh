#!/bin/bash
. "$(dirname "$0")/lib.sh"
start 2026-12-28T14:30:00Z; ok 'after hours: all open, admin back' 'open_ && ls $H/other >/dev/null && cmp -s $T/hosts /etc/hosts && grep -q $USER $T/admins'
cmd(){ ./holdup --socket $T/s "$@" 2>&1; }
ok 'only an administrator can approve a break' '[[ $(q "{\"cmd\":\"pause\",\"minutes\":30}") == *"Only an administrator"* ]]'
who(){ printf '%s\n' Alex "I paint" "$1" test/mock "" "" "" "" "" 1 none no | NO_COLOR=1 ./holdup setup $T/who$1.json >/dev/null; python3 -c "import json;m=json.load(open('$T/who$1.json'))['modes'][0];print(m['name'],m['rules'])"; }
ok 'setup suits students, and everyone else' '[[ $(who yes) == "Study Classes, coursework"* && $(who no) == "Focus Their main work"* ]]'
ok 'settings: free to change now' '[[ $(cmd set gym 17:30-18:30 tue,thu) == *gym* ]]'
ok 'settings: allow and rules' '[[ $(cmd allow bedtime email) == *"blocks shop, projects, fun"* ]] && [[ $(cmd rules gym "No screens") == *gym* ]]'
ok 'settings: bad input refused' '[[ $(cmd set gym 25:00-26:00) == *"bad time"* && $(cmd block bedtime nope) == *Nothing* ]]'
cmd config > $T/mine.json; ok 'settings: save and apply a file' '[[ $(cmd apply $T/mine.json) == *Bedtime* || $(cmd modes) == *bedtime* ]]'; cmd remove gym >/dev/null
printf "I study.\nI get distracted.\n" > $T/me.txt; ok 'about: several lines from a file' 'cmd about $T/me.txt >/dev/null; [[ $(cmd about) == *"I study."*"I get distracted."* ]]'
stop; start 2026-12-28T19:45:00Z; ok 'settings lock before bedtime' '[[ $(cmd set bedtime 23:59-06:00) == *"settings lock 60 minutes before"* ]] && open_'
ok 'reminder before bedtime' 'grep -q "notice: Bedtime in 45 minutes" $T/log'
stop; start 2026-12-28T20:31:00Z; ok 'bedtime: blocked, but email allowed' '! open_ && grep -q reddit.com $T/hosts && ! grep -q mail.google.com $T/hosts'
ok 'bedtime: settings locked' '[[ $(cmd off bedtime) == *"locked during Bedtime"* ]]'
q '{"cmd":"followup","answer":"yes"}' >/dev/null; ai grant "Quickly then." shop 60 urgent_fix; R=$(q "$SAY"); ok 'bedtime: own limit of 10 minutes' '[[ $R == *"\"minutes\":10"* ]]'; ok 'AI gets the bedtime rules' 'grep -q "asleep earlier" $T/last.json && ! grep -q "coursework and exams come first" $T/last.json'
ai grant "ok" email 5 email; q '{"cmd":"done"}' >/dev/null; q '{"cmd":"followup","answer":"yes"}' >/dev/null; q '{"cmd":"emergency","resource":"fun","text":"x"}' >/dev/null
stop; start 2026-12-28T22:30:00Z; ok 'after midnight: still blocked, pass not renewed' '! open_ && [[ $(q "{\"cmd\":\"emergency\",\"resource\":\"fun\",\"text\":\"x\"}") == *"pass is used"* ]]'
stop; start 2026-12-29T04:01:00Z; ok '06:01: open again' 'open_ && ! grep -q Holdup $T/hosts'
stop; ./holdup --base $T/base --hosts $T/hosts --admin-file $T/admins release >/dev/null; ok 'uninstall leaves nothing locked' 'open_ && cmp -s $T/hosts /etc/hosts'
DONE=1
