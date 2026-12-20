#!/usr/bin/env bash
# Fails if the repository contains something that looks like a real secret.
# Public "anon" keys are allowed (they are meant to be public). Run: bash scripts/check_secrets.sh
set -u
fail=0
files=$(git ls-files | grep -vE '(package-lock\.json|\.png$|\.jpg$|\.ico$|\.ttf$|check_secrets\.sh$)')
scan() { # name regex
  hits=$(echo "$files" | xargs -r grep -nIE "$2" 2>/dev/null | head -5)
  if [ -n "$hits" ]; then echo "FOUND: $1"; echo "$hits" | cut -c1-120; fail=1; fi
}
scan "private key block" '-----BEGIN (RSA |EC |OPENSSH |DSA )?PRIVATE KEY-----'
scan "Supabase secret key" 'sb_secret_[A-Za-z0-9_-]{10,}'
scan "GitHub token" '(ghp|gho|ghs|github_pat)_[A-Za-z0-9_]{20,}'
scan "AWS access key" 'AKIA[0-9A-Z]{16}'
scan "Google service account" '"type": *"service_account"'
scan "Slack token" 'xox[abprs]-[A-Za-z0-9-]{10,}'
# A JWT whose payload says service_role (the all-powerful database key).
for tok in $(echo "$files" | xargs -r grep -hoIE 'eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}' 2>/dev/null | sort -u); do
  payload=$(echo "$tok" | cut -d. -f2 | tr '_-' '/+'); pad=$(( (4 - ${#payload} % 4) % 4 ))
  payload="$payload$(printf '=%.0s' $(seq 1 $pad))"
  if echo "$payload" | base64 -d 2>/dev/null | grep -q 'service_role'; then echo "FOUND: a service_role key"; fail=1; fi
done
[ $fail = 0 ] && echo "No secrets found."
exit $fail
