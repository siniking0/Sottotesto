A=https://api.github.com/repos/siniking0/sottotesto
for i in $(seq 1 ${2:-28}); do sleep 20; bash strumenti/lavoro/st.sh $1 > /tmp/s; grep -qE "^ .*completed (failure|success)" /tmp/s && break; done; cat /tmp/s
j=$(grep "completed failure" /tmp/s | grep -oE "[0-9]{9,}" | head -1); [ -n "$j" ] && curl -sSL $A/actions/jobs/$j/logs | grep -v "36;1m" | grep -E "error|o.zip|Librerie|curl:" | cut -c30-300 | sort -u | head -50
