A=https://api.github.com/repos/siniking0/sottotesto
curl -sS "$A/actions/runs?head_sha=$1" | python3 -I -c "
import json,sys
for r in json.load(sys.stdin).get('workflow_runs',[]): print(r['name'],r['id'],r['status'],r['conclusion'])" | while read -r l; do echo "$l"; id=$(echo "$l" | grep -oE '[0-9]{9,}'); curl -sS $A/actions/runs/$id/jobs | python3 -I -c "
import json,sys
for j in json.load(sys.stdin)['jobs']: print('  ',j['id'],j['name'],j['status'],j['conclusion'],[s['name'] for s in j['steps'] if s['status']=='in_progress' or s['conclusion']=='failure'])"; done
