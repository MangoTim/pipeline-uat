# pipeline-uat — the UAT tier of the HKU ENGG Intranet

This repository builds **one** environment: **UAT**, on `192.168.147.111`.

It is the **candidate**. A human starts it, once the code is ready to be
tested. It checks that the source it is asked to build is the source DEV
already built, runs the whole CI band, deploys UAT, and then writes down
**what it deployed** — the promotion record that PROD is promoted from.

```
  pipeline-dev.git
        │  dev-source.env:  branch, fingerprint, build number
        ▼
  ┌───────────────────────┐
  │      pipeline-uat     │  check the tested source → scan → build →
  │   (192.168.147.110)   │  push → scan → deploy UAT → record the promotion
  └───────────┬───────────┘  .111:8097  /  engg_intranet_uat
              │
              │  writes promotion.env:
              │  tag, digest, commit, fingerprint
              ▼
      the human tests UAT — for an hour, overnight, a weekend
              │
              ▼
      pipeline-prod.git  →  a human starts that one
```

---

## The three repositories

The lab is split into **three repositories, one per environment**, so that
each one builds independently and a job can only ever touch the tier it owns:

| Repository | Job | Owns |
|---|---|---|
| `pipeline-dev` | `pipeline-dev` | the CI host (Jenkins, registry, Trivy), the DEV site |
| `pipeline-uat` | `pipeline-uat` | the UAT site, and the promotion record |
| `pipeline-prod` | `pipeline-prod` | the PROD site |

This repository has **no trigger**. That is the point: a push in the middle
of a UAT test would replace the promotion record with bytes nobody looked at.
The UAT site changes only when a human starts this job.

### The branch IS the version

The **same branch name** is used in all three repositories, and it walks from
DEV to UAT to PROD as the release is promoted:

```
  v1.2   in pipeline-dev   →  tested in DEV
  v1.2   in pipeline-uat   →  tested in UAT
  v1.2   in pipeline-prod  →  released to PROD
```

The `BRANCH` parameter names the branch to build; left empty, the job uses
the branch its own SCM is configured with.

---

## What this repository owns

| Path | What it is |
|---|---|
| `Jenkinsfile` | the UAT job |
| `app/` | this repository's copy of the application, at the version this branch carries |
| `ansible/` | the Ansible roles, and the UAT inventory — one host group only |
| `ci/` | `apply-job.sh` and the UAT job XML |
| `scripts/` | the scan and report tooling, and `app_hash.sh` |
| `sites/uat/` | the UAT site bundle |
| `docs/` | where the runbooks are |

### The stages

```
Checkout → Check the DEV-tested source → Resolve Version → Code Scan
         → Build Image → Push to Registry → Image Scan
         → Deploy & Verify → Deploy UAT → Record Promotion
```

### The check that starts it

Before anything is built, the job asks DEV what it built:

```
branch  fingerprint  build number
v1.2    44d3e33c…     7
```

* the branch **and** the fingerprint are there → **PASS**, this exact source
  was built and tested on DEV;
* the branch is there with a **different** fingerprint → **BLOCKED**, DEV
  moved on, so this source was never tested;
* the branch is not there at all → **WARNING**, it has never been built in
  DEV, and the operator should look before going on.

The fingerprint is computed by `scripts/app_hash.sh`, which is the same file
in all three repositories: it hashes the application source in the checkout
and prints one SHA-256.

### The promotion record

After UAT is up and healthy, the job writes

```
/var/jenkins_home/promotions/intranet/uat-<build number>.env
/var/jenkins_home/promotions/intranet/latest.env
```

carrying the tag, the manifest digest, the commit, the fingerprint and the
UAT coordinates. `latest.env` is a copy of the newest one. The PROD job
reads one of these — that is the whole link between the two jobs. The
controller has no parameterized-trigger plugin, so a file is the carrier.

---

## The job

* SCM: `https://github.com/MangoTim/pipeline-uat.git`, branch `*/main`
* Credentials: **none** — the repository is public on GitHub
* Trigger: **none**
* Parameter: `BRANCH`, default empty (= the branch the job is configured with)

The trigger and the parameter live in `ci/jobs/pipeline-uat.xml`, **not** in
the Jenkinsfile: a Declarative `triggers` or `parameters` block applies to
whatever job runs the file, and is re-applied on every run.

### Applying it

```bash
bash ci/apply-job.sh
```

### Starting it

```bash
curl -u admin:<token> -X POST \
  'http://192.168.147.110:8081/job/pipeline-uat/buildWithParameters?BRANCH=v1.2'
```

---

## The addresses

| What | Where |
|---|---|
| Jenkins | `http://192.168.147.110:8081` |
| image registry | `http://192.168.147.110:8082` |
| UAT site | `http://192.168.147.111:8097` |
| UAT database | on the UAT host itself, `engg_intranet_uat` |
| the promotion records | `/var/jenkins_home/promotions/intranet/` |

---

The runbooks are in `MangoTim/hku-calendar`, branch `demo`, `pipeline/docs/`.
See [`docs/README.md`](docs/README.md).
