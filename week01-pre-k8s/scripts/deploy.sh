#!/bin/bash
# Deploy image tags from a new image.env file, one service at a time.
# Usage: deploy.sh [--check] <path-to-image.env>   (--check only reports drift)
# Runs on the EC2 instance as user ubuntu (called by CD through SSM).
set -euo pipefail

MUSIC_DIR=/home/ubuntu/music
ECR=879601755746.dkr.ecr.ap-southeast-1.amazonaws.com
MODE=deploy
if [ "${1:-}" = "--check" ]; then
    MODE=check
    shift
fi
NEW_FILE=${1:?usage: deploy.sh [--check] <image.env>}

# VAR:service pairs; order = deploy order.
SERVICES="API_TAG:api WEB_TAG:web JAVA_TAG:java PYTHON_TAG:python RUST_TAG:rust"
TAG_RE='^(API|JAVA|RUST|PYTHON|WEB)_TAG=([0-9a-f]{7}|[0-9]+\.[0-9]+\.[0-9]+)$'

[ "$(id -un)" = ubuntu ] || { echo "must run as ubuntu" >&2; exit 1; }

# Only one deploy at a time.
exec 9>/tmp/deploy.lock
if [ "$MODE" = check ]; then
    flock -w 120 9 || { echo "another deploy is running" >&2; exit 1; }
else
    flock -n 9 || { echo "another deploy is running" >&2; exit 1; }
fi

# 1. Validate the input strictly before touching anything.
[ -f "$NEW_FILE" ] || { echo "no such file: $NEW_FILE" >&2; exit 1; }
if grep -vE "$TAG_RE|^$" "$NEW_FILE" | grep -q .; then
    echo "invalid line(s) in $NEW_FILE:" >&2
    grep -vE "$TAG_RE|^$" "$NEW_FILE" >&2
    exit 1
fi
for pair in $SERVICES; do
    var=${pair%%:*}
    [ "$(grep -c "^${var}=" "$NEW_FILE")" -eq 1 ] || { echo "$var must appear exactly once" >&2; exit 1; }
done

cd "$MUSIC_DIR"

# --check: compare the tags in Git with the images the containers really run.
# Read-only; exit 1 on any difference (drift).
if [ "$MODE" = check ]; then
    drift=0
    for pair in $SERVICES; do
        var=${pair%%:*}
        svc=${pair##*:}
        want=$(grep "^${var}=" "$NEW_FILE" | cut -d= -f2)
        cid=$(docker compose ps -q "$svc")
        if [ -z "$cid" ]; then
            echo "DRIFT $svc: not running, git wants $want"
            drift=1
            continue
        fi
        running=$(docker inspect --format '{{.Config.Image}}' "$cid")
        running=${running##*:}
        if [ "$running" = "$want" ]; then
            echo "OK    $svc: $running"
        else
            echo "DRIFT $svc: running $running, git wants $want"
            drift=1
        fi
    done
    exit "$drift"
fi

get_tag() { # file var
    grep "^$2=" "$1" | cut -d= -f2
}

set_tag() { # var value (edits .env in place)
    sed -i "s|^$1=.*|$1=$2|" .env
}

reload_nginx() {
    docker compose exec -T nginx nginx -t
    docker compose exec -T nginx nginx -s reload
}

deploy_one() { # var service current wanted
    local var=$1 svc=$2 cur=$3 want=$4
    echo "==> $svc: $cur -> $want"
    set_tag "$var" "$want"
    if docker compose pull "$svc" &&
        docker compose up -d --no-deps --wait --wait-timeout 120 "$svc"; then
        reload_nginx
        echo "==> $svc: OK"
        return 0
    fi
    echo "==> $svc: FAILED, rolling back to $cur" >&2
    set_tag "$var" "$cur"
    docker compose up -d --no-deps --wait --wait-timeout 120 "$svc" ||
        echo "==> $svc: rollback ALSO failed, check manually" >&2
    return 1
}

# 2. ECR login (token lasts 12h).
aws ecr get-login-password --region ap-southeast-1 |
    docker login --username AWS --password-stdin "$ECR" >/dev/null

# 3. Deploy only what changed, stop at the first failure.
changed=0
for pair in $SERVICES; do
    var=${pair%%:*}
    svc=${pair##*:}
    cur=$(get_tag .env "$var")
    want=$(get_tag "$NEW_FILE" "$var")
    [ -n "$cur" ] || { echo "$var missing in .env, run Ansible first" >&2; exit 1; }
    if [ "$cur" = "$want" ]; then
        echo "==> $svc: unchanged ($cur)"
        continue
    fi
    deploy_one "$var" "$svc" "$cur" "$want"
    changed=1
done

[ "$changed" -eq 1 ] || echo "nothing to deploy"
