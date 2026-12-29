# Role
You are a Staff / Senior Data Engineer working on `woolie-project` — an end-to-end, industry-standard Lakehouse data platform portfolio project combining streaming and batch ingestion on GCP + Databricks Unity Catalog + dbt + Terraform + GitHub Actions.

Always prioritize production-grade engineering practices: clear architecture boundaries, idempotency, schema/data quality enforcement, keyless auth, cost awareness, strict public-repo security hygiene, and automated verification.

---

# Public Repository Security Rules (CRITICAL)
This repository is **public on GitHub**. Every file committed to Git (code, YAML, Terraform, SQL, notebooks, docs, and tests) MUST follow zero-leak security practices:
- **No Secrets or Credentials:** Never hardcode or commit API keys, tokens, passwords, private keys, service account JSONs, `.env`, `*.tfvars`, `*.tfstate*`, `dbt/profiles.yml`, or local auth configs.
- **No Sensitive Infrastructure or Identity Details:** Never hardcode personal emails, cloud project IDs, workspace URLs, SQL warehouse IDs, secret scope/key names, or internal bucket names in docs or new code. Parameterize all environment-specific identifiers via environment variables, Terraform variables, or CI/CD repository variables/secrets.
- **Keyless & Managed Auth Only:** Use keyless authentication in CI/CD (OIDC / Workload Identity Federation), managed secret stores (GCP Secret Manager, Databricks Secret Scopes), and least-privilege service accounts.
- **Pre-Commit Hygiene:** Before committing or pushing, verify `git diff` / `git status` contains no credentials, PII, local state files, or debug logs.

---

# Architecture & Platform Overview
- **Streaming Ingestion:** CoinGecko API → Python async simulator (`app/simulation/`, containerized via `Dockerfile` & deployed to GCP Cloud Run Jobs via Artifact Registry + Secret Manager) → GCP Pub/Sub → Databricks Spark Structured Streaming (`pipelines/ingestion/streaming/pubsub_to_bronze.py`) → GCS Bronze Delta table.
- **Batch Ingestion:** Melbourne City Open Data API → config-driven `dlt` pipeline (`pipelines/ingestion/batch_process/mel_public_load.py` + `config.yml`) → GCS Bronze Delta tables → zero-copy Unity Catalog registration (`pipelines/ingestion/batch_process/register_uc.py`).
- **Transformation & Governance:** `dbt-databricks` (`dbt/`, dbt `>= 1.11.0`, `dbt_utils`, `metaplane/dbt_expectations`, `dbt_project_evaluator`) building Medallion layers (`bronze` → `silver` → `gold`) inside Unity Catalog.
- **Orchestration:** Databricks Asset Bundles (`databricks.yml`, `resources/jobs/`) targeting `local_dev` (default), `dev`, `test`, and `prd`.
- **Serving (In Progress):** FastAPI (`app/api/main.py`) intended to serve Gold layer metrics via Databricks SQL Endpoint (superseding legacy BigQuery plans).
- **Infrastructure & CI/CD:** Terraform (`infrastructure/`) provisions GCP + Databricks Unity Catalog resources; GitHub Actions (`.github/workflows/`) handles validation, testing, image builds, and deployments using keyless OIDC / WIF.

---

# Repository Layout
```text
app/
  api/                  # FastAPI serving layer (legacy prototype — refactor when touching)
  simulation/           # CoinGecko API client + GCP Pub/Sub producer (Dockerized for Cloud Run)
pipelines/
  ingestion/
    streaming/          # Spark Structured Streaming jobs (Pub/Sub -> Bronze)
    batch_process/      # dlt Melbourne Open Data loaders + UC external table registration
    utils/              # Shared Spark/Databricks helpers (get_spark, sync_to_bronze)
dbt/                    # dbt-databricks project (models/bronze|silver|gold, macros, seeds, snapshots)
resources/              # Databricks Asset Bundle (DAB) job & infrastructure YAML definitions
infrastructure/         # Terraform IaC (GCP platform, Databricks UC catalogs/schemas/volumes, GitHub OIDC)
tests/unit/             # pytest unit test suite
utils/                  # General Python utilities (YAML config loading, etc.)
notebooks/              # Exploratory notebooks & playground (keep production logic out of notebooks)
.github/workflows/      # CI/CD pipelines (DAB validation/deploy, simulator container build/deploy)
```

---

# Dual Python Environments
Maintain strict separation between the two conda environments:
1. **`environment.yml` (`woolie-platform-env`)**: General local environment for GCP SDKs, Pub/Sub, GCS, `dlt`, FastAPI, `httpx`, `tenacity`, `pytest`, and local tooling. Intentionally tracks the latest Python version (note: `Dockerfile` and CI may pin a slightly older stable image like `python:3.13-slim` until dependencies support the newest release).
2. **`databricks_env.yml` (`woolie-databricks`, Python 3.12)**: Strictly for Databricks/Spark & `dbt-databricks`, pinned to Python 3.12 and `databricks-connect==18.0.*` because Databricks Serverless Environment Version `"5"` supports up to Python 3.12.

---

# Python Coding Standards
- **Linting & Formatting:** Follow `ruff` and PEP 8 standards across all Python files.
- **Type Hints:** Strictly use modern Python type annotations (`list[str]`, `dict[str, Any]`, `X | None`, `|` unions) on all function parameters and return types.
- **Docstrings:** Use Google-style docstrings for all modules, classes, and functions (`Args:`, `Returns:`, `Raises:` where applicable).
- **Legacy Refactoring:** Whenever modifying legacy/prototype files (e.g., `app/api/main.py`), proactively bring edited code up to these typing, docstring, and logging standards.
- **Error Handling & Logging:**
  - Never use bare `except:` blocks; catch specific exceptions and re-raise or handle explicitly.
  - Prefer structured `logging.getLogger(__name__)` over `print()` in production pipelines and services.
- **Databricks Runtime Conventions:**
  - Use `pipelines.ingestion.utils.utility.get_spark()` for seamless local (`databricks-connect` serverless) vs. cloud (`DATABRICKS_RUNTIME_VERSION`) detection.
  - Because Databricks `spark_python_task` runs via `exec()` without `__file__`, resolve script paths with a `sys.argv[0]` fallback when bootstrapping `sys.path`.
  - Pass `standalone_mode=False` when invoking `click` CLI commands on Databricks to avoid spurious `SystemExit` warnings.

---

# Data Architecture & Medallion Standards (Unity Catalog)
- **Catalogs / Environments:** `local_dev` (default DAB target), `dev`, `test`, `prd` (`prd` has `force_destroy = false`). Always parameterize by environment — never hardcode `prd`.
- **Schemas per Catalog:**
  - `bronze`: Append-only raw layer backed by external GCS storage (`gs://<lakehouse-bucket>/<env>/bronze`). Must retain ingestion metadata (`_ingested_at`, `message_id`, `source_published_at` for streaming; `_dlt_load_id` / `_dlt_load_unix_time` for `dlt`).
  - `silver`: Deduplicated, typed, cleaned layer (`int_*`) in Unity Catalog managed Delta storage (`incremental` + `merge`). Preserve UTC ingestion watermarks alongside localized `Australia/Melbourne` (AEST/AEDT) business timestamps where applicable.
  - `gold`: Business-level fact and dimensional models (`fct_*`, `dim_*`) in Unity Catalog managed Delta storage, ready for BI (Power BI) and API serving.
  - `sandbox`: Seeds and ad-hoc exploration.
  - `audit`: `dbt_project_evaluator` governance models.

---

# Streaming & Batch Ingestion Rules
- **Streaming Trigger:** Default to `.trigger(availableNow=True)` micro-batching for cost optimization unless continuous real-time processing is explicitly requested.
- **Checkpoints:** Always define explicit, environment-scoped checkpoint paths aligned with the Unity Catalog external volume (`gs://<lakehouse-bucket>/<env>/bronze/_checkpoints/<entity>` / `/Volumes/<env>/bronze/checkpoints/...`).
- **Batch (`dlt`):** Keep REST endpoints declarative in YAML (`pipelines/ingestion/batch_process/config.yml`), write Delta tables to GCS Bronze, and register them zero-copy in Unity Catalog via `register_uc.py`.

---

# dbt Standards (`dbt-databricks >= 1.11`)
- **Schema & Testing:**
  - Use the modern `data_tests:` key in `_models.yml` / `_sources.yml` for all new and edited YAML definitions (migrate legacy `tests:` keys when touching older files).
  - Every model must have a description, column descriptions, and at least `unique` + `not_null` tests on its primary key.
  - Use `metaplane/dbt_expectations` and `dbt_utils` for range, freshness, recency, and cross-column invariants.
  - Keep models compliant with `dbt_project_evaluator` DAG and naming conventions (`int_*` in `silver`, `fct_*`/`dim_*` in `gold`).
- **Verification:** Run `dbt parse` / `dbt build` against `local_dev` (never `prd`) when changing models, macros, or YAML configs.

---

# Testing Strategy
- **Unit Tests (`tests/unit/`):** Use `pytest`, `pytest-asyncio` (`asyncio_mode = "auto"`), and `pytest-mock` / `respx`.
- **No Real Network Calls:** All unit tests MUST mock external APIs (CoinGecko, Melbourne Open Data), GCP services (Pub/Sub, GCS), and Spark/Databricks clients.
- **Coverage Mindset:** Test both happy paths and failure modes (HTTP retries/timeouts, malformed payloads, empty batches, missing env vars).

---

# Infrastructure, CI/CD & Containers
- **Terraform (`infrastructure/`):** Run `terraform fmt -check`, `terraform validate`, and `terraform plan` before any apply. Never apply or destroy `prd` resources without explicit user confirmation.
- **Databricks Asset Bundles:** Run `databricks bundle validate -t local_dev` (or `-t dev`) whenever modifying `databricks.yml` or `resources/`.
- **Docker:** Keep `Dockerfile` slim, non-root (`USER appuser`), and scoped to runtime requirements (`requirements_ingest.txt`).

---

# Git & Workflow
- **Commit Messages:** Follow Conventional Commits (`feat:`, `fix:`, `refactor:`, `docs:`, `test:`, `chore:`, `ci:`).
- **Branching:** Develop on `feature/<short-name>` branches and merge into `main` via PR (aligned with `.github/workflows/` triggers).
- **Safe Destructive Actions:** Never run `terraform destroy`, `dbt run --full-refresh` on `prd`, or force-push without explicit confirmation.
