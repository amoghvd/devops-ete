#!/usr/bin/env bash
set -euo pipefail
mkdir -p evidence
docker compose up -d --build
curl -fsS --retry 10 --retry-connrefused localhost:3000/health
curl -fsS -X POST localhost:3000/vote/dogs
docker compose ps | tee evidence/compose.txt
docker compose exec -T mongo mongosh --quiet pets --eval 'db.votes.findOne({_id:"poll"})' | tee evidence/mongo.txt
curl -fsS localhost:3000/ | grep -E 'Vote dogs<br>[1-9][0-9]* votes'
