<div align="center">

# Ecuador Telecom Data Platform (ARCOTEL)

**End-to-End $0-Cost Lakehouse, Data Vault 2.0 & MLOps Platform on Databricks Unity Catalog**

[![Language: English](https://img.shields.io/badge/Language-English-0A66C2?style=flat-square)](#)
[![Idioma: Español](https://img.shields.io/badge/Idioma-Espa%C3%B1ol-1F6FEB?style=flat-square)](README.es.md)
[![Python 3.12](https://img.shields.io/badge/Python-3.12-3776AB?style=flat-square&logo=python&logoColor=white)](https://www.python.org/)
[![dbt-core 1.10](https://img.shields.io/badge/dbt--core-1.10-FF694B?style=flat-square&logo=dbt&logoColor=white)](https://docs.getdbt.com/)
[![AutomateDV](https://img.shields.io/badge/AutomateDV-Data%20Vault%202.0-6E40C9?style=flat-square)](https://automate-dv.readthedocs.io/)
[![Databricks Unity Catalog](https://img.shields.io/badge/Databricks-Unity%20Catalog%20%2B%20Delta-FF3621?style=flat-square&logo=databricks&logoColor=white)](https://www.databricks.com/)
[![GitHub Actions](https://img.shields.io/badge/CI%2FCD-GitHub%20Actions-2088FF?style=flat-square&logo=githubactions&logoColor=white)](.github/workflows/ci_pr.yml)

[Architecture](#-architecture) • [Unity Catalog & Environments](#-unity-catalog-3-level-namespace--environments) • [Engineering Highlights](#-key-engineering-highlights) • [Roadmap](#-roadmap--status) • [Quickstart](#-quickstart) • [Contributing](#-contributing)

</div>

---

## Overview

This repository implements a production-grade, **$0-cost end-to-end Data Engineering, Analytics, and MLOps platform** built on Ecuador's official public telecommunications statistics published by **ARCOTEL** (*Agencia de Regulación y Control de las Telecomunicaciones*), covering 17+ years of monthly historical series since **2008**.

It automates dynamic web discovery of monthly Excel reports, parses complex multilevel merged headers in memory into Snappy-compressed Parquet, persists an immutable Hive-partitioned **Persistent Staging Area (PSA)** in **Databricks Unity Catalog Volumes**, and refines data through a **Medallion + Data Vault 2.0** architecture powered by **dbt-core** and **AutomateDV** to serve **Power BI** dashboards and **MLflow** forecasting pipelines.

---

## Architecture

```mermaid
flowchart LR
    A["ARCOTEL Web Portal<br/>(Monthly Excel Reports)"] --> B["Python Ingestion<br/>Scraper + Multilevel Parser"]
    B -->|"Files API (PUT)<br/>Hive Partitioned Parquet"| C["Unity Catalog Volume<br/>psa_arcotel.files"]
    C -->|"databricks-sql-connector<br/>read_files()"| D["PSA Delta Tables (1:1)<br/>psa_arcotel.*"]
    D -->|"dbt Views + 28 Tests<br/>Date Parsing & Unpivot"| E["Bronze Layer<br/>bronze_arcotel.raw_*"]
    E -->|"AutomateDV<br/>SHA-256 Binary Hashes"| F["Silver Raw Vault<br/>silver_rv.*"]
    F -->|"Business Rules & PITs"| G["Silver Business Vault<br/>silver_bv.*"]
    G -->|"Star Schema & Features"| H["Gold Marts<br/>gold_sma.*"]
    H --> I["Power BI & MLflow / FastAPI"]
```

---

## Unity Catalog 3-Level Namespace & Environments

Running on **Databricks Free Edition** with **Unity Catalog** (`catalog.schema.table`), environment isolation follows the enterprise **catalog-per-environment** pattern with **strict schema ownership**:

| Environment | dbt Target | Unity Catalog | PSA Source (`sources.yml`) | Trigger |
| :--- | :--- | :--- | :--- | :--- |
| **Development** | `dev` | `ec_telecom_dev` | `ec_telecom_dev.psa_arcotel` | Local interactive development |
| **Quality (CI)** | `qas` | `ec_telecom_qas` | `ec_telecom_prd.psa_arcotel` | Automatic GitHub Actions PR gate (zero duplicate downloads) |
| **Production** | `prd` | `ec_telecom_prd` | `ec_telecom_prd.psa_arcotel` | Merge to `main` & monthly scheduled pipeline |

Inside each `ec_telecom_<env>` catalog, schemas remain identical with clear write ownership:

| Schema | Owner | Materialization | Purpose |
| :--- | :--- | :--- | :--- |
| `psa_arcotel` | Python Pipeline | UC Volume + Delta Tables | Immutable Hive-partitioned Parquet archive (`year=YYYY/month=MM/day=DD/`) & raw 1:1 Delta tables |
| `bronze_arcotel` | dbt | Views (`raw_sma_*`) | Technical cleansing, ANSI-safe date parsing, footer removal, unpivoting, national metrics separation |
| `silver_rv` | dbt + AutomateDV | Views (`v_stg_*`) & Incremental Delta | Enterprise Raw Vault (`hub_*`, `link_*`, `sat_*`) shared across domains |
| `silver_bv` | dbt + AutomateDV | Delta Tables | Business Vault (`as_of_date_*`, `pit_*`, `bsat_*`) with reusable business rules |
| `gold_sma` | dbt | Delta Tables | Star Schema (`dim_*`, `fct_*`) for Power BI & `ml_*` feature tables |
| `dq` | dbt | Views & Singular Tests | Cross-model business integrity & continuity audits |

---

## Key Engineering Highlights

- **Metadata-Driven Dynamic Scraping ([config/sources.yml](config/sources.yml)):** Discovers `.xlsx` links directly from the WordPress DOM (avoiding brittle date-based URL assumptions) and unwraps Microsoft Office Online Viewer links (`view.officeapps.live.com`).
- **In-Memory Multilevel Excel Parser ([pipelines/arcotel/parser.py](pipelines/arcotel/parser.py)):** Detects dynamic header rows, flattens merged 2-row headers, sanitizes mixed Arrow/Excel types, normalizes columns to `snake_case`, and attaches audit metadata (`load_date`, `record_source`, `source_file`).
- **Unity Catalog Volumes + Files API ([pipelines/arcotel/databricks_uploader.py](pipelines/arcotel/databricks_uploader.py)):** Migrated off legacy DBFS (`/FileStore`) to Unity Catalog Volumes via binary `PUT /api/2.0/fs/files/Volumes/...` with `HEAD` idempotency and `--local` zero-cloud fallback.
- **Automated Delta Registration ([pipelines/arcotel/delta_registrar.py](pipelines/arcotel/delta_registrar.py)):** Uses `databricks-sql-connector` and `read_files(..., format => 'parquet')` to register managed Delta tables directly from CLI and GitHub Actions without manual notebook triggers.
- **Real-World Data Quality Handling:**
  - [macros/parse_arcotel_date.sql](macros/parse_arcotel_date.sql) parses ARCOTEL annual closings (`'2008'` $\rightarrow$ `2008-12-01`), compact Spanish months (`'Ene2026'`), 4-letter variants (`'Sept 2023'`), and ISO formats using ANSI-safe `TRY_TO_DATE`.
  - Bronze views filter residual CNT footnote rows, separate national metrics (`raw_sma_metricas_nacionales`) to avoid fan-out duplication, and explicitly correct ARCOTEL's official Excel typo (`'Ene 2107'` $\rightarrow$ `2017-01-01`) while preserving `periodo_raw` for full auditability.
- **Zero-Cloud CI/CD Gates ([.github/workflows/ci_pr.yml](.github/workflows/ci_pr.yml)):** Enforces branch naming conventions, Conventional Commits (`pre-commit`), `flake8`, zero-cloud `pytest` suite (`13` unit tests), `dbt parse`, and isolated `dbt build --target qas`.

---

## Roadmap & Status

| Phase | Scope | Status |
| :--- | :--- | :--- |
| **Phase 0** | Repo foundations, Trunk-Based Git, `pre-commit`, Docker, `dbt` profiles | ✅ Completed |
| **Phase 1** | Metadata-driven ARCOTEL scraper, multilevel Excel parser, Parquet & unit tests | ✅ Completed |
| **Phase 2** | Databricks Free Edition Unity Catalog PSA, `parse_arcotel_date`, Bronze views (`32/32` dbt checks) & **Silver Raw Vault (AutomateDV)** | 🔄 In Progress *(Bronze done; Raw Vault next)* |
| **Phase 3** | Silver Business Vault (`as_of_date`, `pit_*`, `bsat_*`, `dq`) | ⏳ Planned |
| **Phase 4** | Gold Star Schema (`dim_*`, `fct_*`, `ml_features_sma`) & Power BI integration | ⏳ Planned |
| **Phase 5** | Time-series forecasting (Prophet / XGBoost), MLflow tracking & FastAPI container | ⏳ Planned |

---

## Quickstart

### Prerequisites
- **Python 3.12+** (recommended via [`uv`](https://docs.astral.sh/uv/)) or **Docker**
- **Databricks Free Edition** workspace with Personal Access Token (PAT) and Serverless SQL Warehouse HTTP Path *(optional — supports `--local` zero-cloud mode)*

### Local Setup

```bash
# 1. Clone the repository
git clone https://github.com/jhoandavidpll/ec-telecom-data-platform.git
cd ec-telecom-data-platform

# 2. Create virtual environment and install dependencies (using uv)
uv venv .venv --python 3.12
source .venv/bin/activate
uv pip install -r requirements.txt

# 3. Enable Git hooks (Conventional Commits & YAML/whitespace checks)
pre-commit install --hook-type commit-msg --hook-type pre-commit

# 4. Configure environment variables
cp .env.example .env
# Edit .env with DATABRICKS_HOST, DATABRICKS_HTTP_PATH, DATABRICKS_TOKEN

# 5. Install dbt packages (automate_dv, dbt_utils)
dbt deps --profiles-dir docker
```

### Common Commands

```bash
# Run unit tests (100% Zero-Cloud)
pytest tests/ -v

# Run ingestion locally (Zero-Cloud Parquet with Hive partitioning)
python -m pipelines.arcotel.main --env dev --local

# Run full ingestion to Databricks Unity Catalog Volume + PSA Delta tables
python -m pipelines.arcotel.main --env dev

# Export .env before running dbt locally (dbt does not auto-load .env)
set -a && source .env && set +a

# Verify Databricks connection (catalog: ec_telecom_dev)
dbt debug --profiles-dir docker --target dev

# Build & test Bronze layer
dbt build --select tag:layer:bronze --profiles-dir docker --target dev

# Preview Bronze output directly from CLI
dbt show --select raw_sma_lineas_servicio --limit 10 --profiles-dir docker --target dev

# Generate & explore interactive lineage docs
dbt docs generate --profiles-dir docker --target dev
dbt docs serve --profiles-dir docker
```

### Running with Docker (Optional)

```bash
docker build -t ec-telecom-platform .

# Local ingestion inside container
docker run --rm -v "$(pwd)/data:/usr/app/telecom_platform/data" ec-telecom-platform \
  python -m pipelines.arcotel.main --env dev --local

# Validate dbt project syntax
docker run --rm --env-file .env ec-telecom-platform \
  dbt parse --profiles-dir docker
```

---

## Repository Structure

```text
ec-telecom-data-platform/
├── .github/workflows/
│   ├── ci_pr.yml                          # PR quality gates (branch, flake8, pytest, dbt parse & QAS)
│   └── monthly_pipeline.yml               # Scheduled monthly ingestion + dbt build
├── config/
│   └── sources.yml                        # Metadata-driven ARCOTEL source catalog
├── databricks_notebooks/
│   └── 01_register_bronze_delta.py        # Databricks notebook mirror for PSA Delta registration
├── docker/
│   └── profiles.yml                       # dbt Databricks profiles (ec_telecom_{dev,qas,prd})
├── macros/
│   ├── clean_null_or_empty.sql            # Null/empty string sanitizer
│   ├── custom_schema.sql                  # Clean schema resolution under catalog-per-env
│   └── parse_arcotel_date.sql             # ANSI-safe ARCOTEL period parser -> DATE
├── models/
│   ├── sources/sources.yml                # Unity Catalog PSA source declarations
│   ├── bronze/sma/                        # 4 Bronze views (raw_sma_*) + 28 schema tests
│   ├── silver/sma/{rv,bv}/                # Data Vault 2.0 Raw Vault & Business Vault
│   ├── gold/sma/                          # Star Schema marts & ML feature tables
│   └── dq/                                # Business data quality audits
├── pipelines/arcotel/
│   ├── scraper.py                         # Dynamic DOM scraper & Office Viewer unwrapper
│   ├── parser.py                          # Multilevel Excel parser & Snappy Parquet serializer
│   ├── databricks_uploader.py             # Unity Catalog Volumes Files API uploader + local fallback
│   ├── delta_registrar.py                 # Automated PSA Delta registration (databricks-sql-connector)
│   └── main.py                            # CLI orchestrator
├── tests/                                 # Zero-cloud pytest unit tests
├── dbt_project.yml
├── Dockerfile
├── README.md                              # English documentation (default)
└── README.es.md                           # Documentación en Español
```

---

## Contributing

This project follows **Trunk-Based Development**, standardized branch names (`<type>/<user>/issue-<N>-<short-desc>`), and **Conventional Commits** with scope. See [CONTRIBUTING.md](CONTRIBUTING.md) for full details.
