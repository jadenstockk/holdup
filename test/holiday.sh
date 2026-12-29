#!/bin/bash
# Holiday mode: gentler, and it ends by itself.
. "$(dirname "$0")/lib.sh"
cmd(){ ./holdup --socket $T/s --now 2026-12-28T14:30:00Z "$@" 2>&1; }
export NO_COLOR=1
start 2026-12-28T14:30:00Z
ok 'a holiday needs an end' '[[ $(cmd holiday on) == *"bad date"* && $(cmd holiday 2020-01-01) == *"already been"* ]]'
ok 'start a holiday' '[[ $(cmd holiday 2027-01-03) == *"Gentler rules until 2027-01-03"* ]]'
stop; start 2026-12-28T20:45:00Z; ok 'bedtime starts an hour later' 'open_ && [[ $(q "{\"cmd\":\"status\"}") == *"\"holiday\":true"* ]]'
ok 'settings still lock before it' '[[ $(cmd holiday off) == *"settings lock"* ]]'
stop; start 2026-12-28T21:31:00Z; ok 'then it does block' '! open_'
ai grant "Enjoy." shop 60 fun; R=$(q "$SAY"); ok 'with a longer session and allowance' '[[ $R == *"\"minutes\":20"* && $R == *"\"allowanceMinutes\":45"* ]]'
ok 'the AI knows' 'grep -q "ON HOLIDAY until 2027-01-03" $T/last.json'
stop; start 2026-12-29T04:01:00Z; ok 'the morning ends when it always did' 'open_'
stop; start 2027-01-04T07:00:00Z; ok 'afterwards, focus is back by itself' '! open_ && [[ $(q "{\"cmd\":\"status\"}") == *"\"holiday\":false"* ]]'
stop; python3 -c "import json;p='$T/base/config.json';c=json.load(open(p));c['holiday']['until']='2027-01-04';json.dump(c,open(p,'w'))"; start 2027-01-04T07:00:00Z; ok 'no study hours during a holiday' 'open_'
DONE=1
