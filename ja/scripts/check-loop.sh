#!/usr/bin/env bash
# 短い版: 名前が PREFIX で始まるプロジェクトごとに、Security Advisor の lint と sql/audit.sql の結果行を表示する。
# 読み取りのみ。Supabase CLI（ログイン済み）と Node.js（JSON を読むため）が必要。
#   bash scripts/check-loop.sh client-
set -euo pipefail
PREFIX="${1:?使い方: check-loop.sh <プロジェクト名の先頭>}"
cd "$(dirname "$0")/.."
SQL="$PWD/sql/audit.sql"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT   # CLI はここに小さな supabase/.temp フォルダを作る
cd "$WORK"
supabase projects list -o json 2>/dev/null |
  node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{for(const p of JSON.parse(s))if(p.name.startsWith(process.argv[1]))console.log(p.ref,p.name,p.status)})' "$PREFIX" |
while read -r ref name status; do
  echo "=== $name ($status)"
  if [ "$status" != "ACTIVE_HEALTHY" ]; then echo "  スキップ（停止中）"; continue; fi
  echo "--- アドバイザー"
  supabase db advisors --linked --project-ref "$ref" --type security --level info --output-format json 2>/dev/null </dev/null |
    node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{for(const l of JSON.parse(s).results??[])console.log(" ",l.level.padEnd(5),l.name,"|",l.metadata?.schema?l.metadata.schema+"."+l.metadata.name:l.metadata?.entity)})'
  echo "--- audit.sql"
  supabase db query --linked --project-ref "$ref" -f "$SQL" --output-format json 2>/dev/null </dev/null |
    node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{for(const r of JSON.parse(s).rows??[])console.log(" ",r.severity.padEnd(5),r.check,"|",r.object)})'
done
