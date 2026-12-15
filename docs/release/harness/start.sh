#!/bin/bash
cd "$(dirname "$0")"; S=$PWD
pkill -f be14_server.py; sleep 1
if [ "$FRESH" = 1 ]; then rm -rf $S/run; fi; mkdir -p $S/run/media; set -a; . ./e2e.env; set +a
export ACCOUNT_DELETION_JOURNAL_PATH=$S/run/delete.jsonl MEDIA_ROOT=$S/run/media ONLINE_PAYMENTS_ENABLED=false WHATSAPP_OTP_ENABLED=false PUSH_NOTIFICATIONS_ENABLED=false MOBILE_LEAD_INTAKE_ENABLED=false
cd be14/repo/backend
PYTHONPATH=. nohup /private/tmp/claude-501/s/477224252780/scratchpad/venv-ci/bin/python $S/be14_server.py $S/run 8795 > $S/server.log 2>&1 &
for i in $(seq 1 60); do curl -sf http://127.0.0.1:8795/healthz >/dev/null && echo up && exit 0; sleep 0.5; done; echo FAILED; tail -8 $S/server.log
