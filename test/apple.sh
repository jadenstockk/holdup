#!/bin/bash
# Apple Intelligence as the judge. A script answers in the model's place, so this runs on any Mac.
. "$(dirname "$0")/lib.sh"
python3 -c "import json;p='$T/base/config.json';c=json.load(open(p));c['model']='apple';json.dump(c,open(p,'w'))"; rm $T/base/openrouter.key
printf '#!/bin/bash\ncat > %s/asked.json; cat %s/think.json\n' $T $T > $T/think; chmod +x $T/think
says(){ printf '{"decision":{"decision":"%s","message":"%s","resources":[%s],"minutes":%s,"category":"%s"}}' "$1" "$2" "$3" "$4" "$5" > $T/think.json; }
start 2026-12-28T08:00:00Z
says ask "Who is affected?" "" 0 other; R=$(q "$SAY"); ok 'it can ask, without a key' '[[ $R == *"Who is affected"* ]] && ! open_'
ok 'it sees the rules, calendar and conversation' 'grep -q "Classes, coursework" $T/asked.json && grep -q "PHYS exam" $T/asked.json && grep -q "Them: checkout is down" $T/asked.json'
ok 'and the prompt is short enough for it' '[ $(python3 -c "import json;print(len(json.load(open(\"$T/asked.json\"))[\"instructions\"]))") -lt 6000 ]'
says grant "Go." '"shop"' 999 urgent_fix; R=$(q "$SAY"); ok 'the service still sets the limits' '[[ $R == *"\"minutes\":25"* ]] && open_'
q '{"cmd":"done"}' >/dev/null; echo '{"error":"still getting ready"}' > $T/think.json; R=$(q "$SAY"); ok 'not ready: says so and stays locked' '[[ $R == *"still getting ready"* ]] && ! open_'
echo nonsense > $T/think.json; R=$(q "$SAY"); ok 'nonsense: stays locked' '[[ $R == *"answer. Try again"* ]] && ! open_'
R=$(q '{"cmd":"emergency","resource":"shop","text":"x"}'); ok 'the emergency pass needs no model' 'open_'
ok 'nothing went to OpenRouter' '[ ! -e $T/last.json ]'
ok 'no key is asked for' '! ./holdup --base $T/base needs-key'
DONE=1
