#!/bin/bash
# Set deploy/image.env to the newest image tag that CI pushed to ECR.
# Usage: bump-tag.sh [app ...]    (apps: api web java rust python; default: all)
# Runs on the dev box (needs read access to ECR). It only edits the file:
# you review `git diff`, commit, open the PR, and approve the Deploy workflow.
set -euo pipefail

FILE=${IMAGE_ENV:-$(dirname "$0")/../deploy/image.env}
REGION=ap-southeast-1
APPS=${*:-api web java rust python}

[ -f "$FILE" ] || { echo "no such file: $FILE" >&2; exit 1; }

changed=0
for app in $APPS; do
    case "$app" in
        api | web | java | rust | python) ;;
        *) echo "unknown app: $app (use api web java rust python)" >&2; exit 1 ;;
    esac
    var="$(echo "$app" | tr '[:lower:]' '[:upper:]')_TAG"

    # Newest tag shaped like a sha7. Untagged attestation manifests and
    # release tags (X.Y.Z) are ignored on purpose.
    new=$(aws ecr describe-images --region "$REGION" --repository-name "music-$app" --output json |
        jq -r '[.imageDetails[] | select(.imageTags) |
                {t: (.imageTags[] | select(test("^[0-9a-f]{7}$"))), p: .imagePushedAt}]
               | sort_by(.p) | last | .t // empty')
    [ -n "$new" ] || { echo "$app: no sha7 image in ECR" >&2; exit 1; }

    cur=$(grep "^${var}=" "$FILE" | cut -d= -f2)
    [ -n "$cur" ] || { echo "$var missing in $FILE" >&2; exit 1; }

    if [ "$cur" = "$new" ]; then
        echo "$app: up to date ($cur)"
    else
        sed -i "s|^${var}=.*|${var}=${new}|" "$FILE"
        echo "$app: $cur -> $new"
        changed=1
    fi
done

[ "$changed" -eq 1 ] && echo "Edited $FILE. Review with: git diff" || echo "Nothing to change."
