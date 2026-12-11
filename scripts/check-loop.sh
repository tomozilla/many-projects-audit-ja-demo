#!/usr/bin/env bash
# The short version: for every project whose name starts with PREFIX, print the Security Advisor lints
# and the rows of sql/audit.sql. Read only. Needs the Supabase CLI (logged in) and Node.js (to read JSON).
#   bash scripts/check-loop.sh client-
set -euo pipefail
PREFIX="${1:?usage: check-loop.sh <project-name-prefix>}"
cd "$(dirname "$0")/.."
SQL="$PWD/sql/audit.sql"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT   # the CLI writes a small supabase/.temp folder here
cd "$WORK"
supabase projects list -o json 2>/dev/null |
  node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{for(const p of JSON.parse(s))if(p.name.startsWith(process.argv[1]))console.log(p.ref,p.name,p.status)})' "$PREFIX" |
while read -r ref name status; do
  echo "=== $name ($status)"
  if [ "$status" != "ACTIVE_HEALTHY" ]; then echo "  skipped (not running)"; continue; fi
  echo "--- advisor"
  supabase db advisors --linked --project-ref "$ref" --type security --level info --output-format json 2>/dev/null </dev/null |
    node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{for(const l of JSON.parse(s).results??[])console.log(" ",l.level.padEnd(5),l.name,"|",l.metadata?.schema?l.metadata.schema+"."+l.metadata.name:l.metadata?.entity)})'
  echo "--- audit.sql"
  supabase db query --linked --project-ref "$ref" -f "$SQL" --output-format json 2>/dev/null </dev/null |
    node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{for(const r of JSON.parse(s).rows??[])console.log(" ",r.severity.padEnd(5),r.check,"|",r.object)})'
done
