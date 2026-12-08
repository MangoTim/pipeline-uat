#!/usr/bin/env bash
# apply-job.sh — put the pipeline-uat job on the controller.
#
# The controller belongs to no single repository. Each repository owns the
# job that builds its OWN tier, and this script is how the UAT repository
# claims its job: it POSTs ci/jobs/pipeline-uat.xml to the controller over
# the REST API. The job is CREATED if it is not there and UPDATED if it is.
#
# It is idempotent. Run it again and it changes only what it has to.
#
# Usage:
#
#     bash apply-job.sh
#
# It runs on the CI host (192.168.147.110), because the API token lives
# there:
#
#     /etc/hku-ci/admin-token.txt     the admin API token
#     /etc/hku-ci/jenkins.env         the admin password
#
# Override the controller for another site:
#
#     JENKINS_URL=http://other:8081 bash apply-job.sh
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

JOB_NAME="pipeline-uat"
JOB_XML="${HERE}/jobs/${JOB_NAME}.xml"

JENKINS_URL="${JENKINS_URL:-http://192.168.147.110:8081}"
ADMIN_USER="${JENKINS_ADMIN_USER:-admin}"
TOKEN_FILE="${JENKINS_TOKEN_FILE:-/etc/hku-ci/admin-token.txt}"

log() { printf '  %s\n' "$*"; }

if [ ! -f "${JOB_XML}" ]; then
    echo "ERROR: ${JOB_XML} is missing." >&2
    exit 1
fi

if [ ! -f "${TOKEN_FILE}" ]; then
    echo "ERROR: ${TOKEN_FILE} is missing." >&2
    echo "       Run pipeline-dev/ci/install-ci-host.sh on the CI host first —" >&2
    echo "       it creates the admin account and the API token." >&2
    exit 1
fi

TOKEN="$(cat "${TOKEN_FILE}")"
COOKIE_JAR="$(mktemp /tmp/hku-job-cookies.XXXXXX)"
trap 'rm -f "${COOKIE_JAR}"' EXIT

# The token authenticates, but it does NOT exempt the request from CSRF
# protection — so a crumb is needed here too, and therefore the same
# session, and therefore the same cookie jar.
CRUMB="$(curl -fsS -c "${COOKIE_JAR}" -b "${COOKIE_JAR}" \
    -u "${ADMIN_USER}:${TOKEN}" \
    "${JENKINS_URL}/crumbIssuer/api/json" \
    | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["crumbRequestField"]+":"+d["crumb"])')"

# The charset on the Content-Type is not decoration. POSTing config.xml
# goes through a reader that takes its encoding from the REQUEST, not from
# the <?xml ... encoding='UTF-8'?> declaration in the file: the servlet
# spec's default is ISO-8859-1. A file with a UTF-8 em dash in a comment
# then arrives as U+0080 and the parser rejects it with "An invalid XML
# character (Unicode: 0x80) was found in the comment". The job files are
# kept pure ASCII as well, so a hand-edited copy cannot reintroduce the
# problem.
if curl -fsS -o /dev/null -c "${COOKIE_JAR}" -b "${COOKIE_JAR}" \
    -u "${ADMIN_USER}:${TOKEN}" "${JENKINS_URL}/job/${JOB_NAME}/api/json" 2>/dev/null; then
    curl -fsS -c "${COOKIE_JAR}" -b "${COOKIE_JAR}" \
        -u "${ADMIN_USER}:${TOKEN}" \
        -H "${CRUMB}" \
        -X POST "${JENKINS_URL}/job/${JOB_NAME}/config.xml" \
        -H "Content-Type: application/xml; charset=UTF-8" \
        --data-binary "@${JOB_XML}" >/dev/null
    log "job ${JOB_NAME}: updated"
else
    curl -fsS -c "${COOKIE_JAR}" -b "${COOKIE_JAR}" \
        -u "${ADMIN_USER}:${TOKEN}" \
        -H "${CRUMB}" \
        -X POST "${JENKINS_URL}/createItem?name=${JOB_NAME}" \
        -H "Content-Type: application/xml; charset=UTF-8" \
        --data-binary "@${JOB_XML}" >/dev/null
    log "job ${JOB_NAME}: created"
fi

log "the job has NO trigger — a human starts it"
log "start it with: curl -u ${ADMIN_USER}:<token> -X POST '${JENKINS_URL}/job/${JOB_NAME}/buildWithParameters?BRANCH='"
