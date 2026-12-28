#!/usr/bin/env bash
# tries to commit a throwaway private key; the pre-commit hook must block it
cd "$(dirname "$0")/.."
git diff --cached --quiet || { echo "commit or unstage your changes first"; exit 1; }
openssl genrsa 2048 > leak-test.txt 2>/dev/null
git add leak-test.txt
if git commit -q -m "test: fake secret"; then
  git reset -q --soft HEAD~1
  echo "NOT BLOCKED: fix the hook"
else
  echo "BLOCKED: secret did not enter git history"
fi
git restore --staged leak-test.txt
rm leak-test.txt
