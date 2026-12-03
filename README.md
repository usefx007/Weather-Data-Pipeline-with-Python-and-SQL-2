# Weather Data Pipeline with Python and SQL Server

A team-built weather data engineering project using the Open-Meteo Historical Archive API. The pipeline extracts hourly observations for five Egyptian cities, transforms and deduplicates the snapshots, loads them into a **Microsoft SQL Server** warehouse, and exposes SQL analytics. Apache Airflow orchestrates the stages. PostgreSQL is used only for Airflow's internal metadata database.

## Team and responsibilities

| Team Member | Focus Area | What is present in this repository | Status |
|---|---|---|---|
| **Mohamed Mahmoud** | Data Extraction | Python extraction, configuration, one sample raw JSON per city, automated tests | Done |
| **Seif Moataz** | Data Cleaning & Transformation | Pandas loading, deduplication, cleaning, quality reporting, automated tests | Done |
| **Youssef Ali** | Database Design & Ingestion | SQL Server schema scripts, Python load pipeline, validation, tests, database notebook | Done |
| **Bedeir Abdelhamid** | Advanced SQL & Analytics | SQL Server analytical views and analysis notebook | Done |
| **Mohamed Mosad** | Workflow Orchestration | Airflow DAG and Docker Compose configuration | Partial — stack/DAG execution still needs verification |
| **Ibrahim Mohamed** | Containerization & DevOps | Docker Compose service configuration and environment-variable template | Partial — no Dockerfile or CI/CD workflow exists |

Docker Compose is present under `orchestration/`. There is currently **no Dockerfile and no CI/CD configuration**; both remain open items. No claim is made that the container stack has been fully validated.

## Architecture

```mermaid
flowchart TD
    API[Open-Meteo Historical Archive API]
    EX[extraction/]
    RAW[data/raw/]
    TR[transformation/]
    PROC[data/processed/]
    DB[database/ — SQL Server]
    AN[analytics/]
    AIR[orchestration/ — Airflow]
    PG[(PostgreSQL — Airflow metadata only)]
    API --> EX --> RAW --> TR --> PROC --> DB --> AN
    AIR -. orchestrates .-> EX
    AIR -. orchestrates .-> TR
    AIR -. orchestrates .-> DB
    AIR --> PG
```

## Repository structure

```text
.
├── README.md
├── .gitignore
├── .env.example
├── docs/
│   ├── data_contract.md
│   ├── ERD.md
│   ├── TESTING.md
│   ├── AIRFLOW_HANDOFF.md
│   └── AUDIT_REPORT.md
├── data/
│   ├── raw/                 # one tracked sample JSON per city; generated snapshots ignored
│   └── processed/           # generated CSVs/reports ignored
├── extraction/              # API extraction code, config, tests
├── transformation/          # loading, deduplication, cleaning, tests
├── database/                # SQL Server scripts, Python package, tests, notebook
├── analytics/               # SQL views and analysis notebook
└── orchestration/
    ├── dags/                # Airflow DAG definitions
    ├── plugins/
    └── docker-compose.yml
```

## Clone the repository

```bash
git clone https://github.com/usefx007/Weather-Data-Pipeline-with-Python-and-SQL.git
cd Weather-Data-Pipeline-with-Python-and-SQL
```

The supplied ZIP did not include Git remote metadata, so the corrected SQL-named GitHub slug above could not be verified against the upstream repository. Confirm that the remote repository has been renamed to this slug before using the clone command.

## Prerequisites

- Python 3.10+ and `pip`.
- ODBC Driver 18 for SQL Server for Python-to-SQL-Server connections.
- A reachable SQL Server instance for database integration and analytics.
- Docker Compose v2 only if running the optional local Airflow/SQL Server stack.

## Local Python setup

Create and activate a virtual environment from the repository root, then install the component requirements you need:

```bash
python -m venv .venv
# Windows PowerShell: .venv\Scripts\Activate.ps1
# Linux/macOS: source .venv/bin/activate
pip install -r extraction/requirements.txt
pip install -r transformation/requirements.txt
pip install -r database/requirements-dev.txt
pip install -r analytics/requirements.txt
```

Copy `.env.example` to `.env` at the repository root and edit the values required by the components you intend to run. `.env` is ignored by Git. For local Windows SQL Server authentication, `DB_AUTH=windows` can be used; for SQL authentication, set `DB_AUTH=sql`, `DB_USER`, and `DB_PASSWORD`.

## Run extraction

From the repository root:

```bash
python extraction/extract_weather.py
```

Raw snapshots are written under `data/raw/<city_key>/`. Extraction logs remain under `extraction/logs/`. The tracked JSON files are examples only; new snapshots are ignored by Git.

## Run transformation

From the repository root:

```bash
python transformation/pipeline.py
# Optional: preserve missing values without interpolation
python transformation/pipeline.py --no-impute
```

The default input is `data/raw/`. Generated files are written to `data/processed/`, including `weather_staging.csv` for the database load.

## Run database stages

Run commands from the repository root:

```bash
python -m pip install -r database/requirements-dev.txt
cd database
python -m src.run_pipeline --help
```

Configure the root `.env` first. SQL Server setup scripts are in `database/sql/`; run `01_create_database.sql` followed by `02_seed_cities.sql` using SSMS or `sqlcmd`. See [database setup](database/README.md) and [testing instructions](docs/TESTING.md).

## Run tests

From the repository root:

```bash
(cd extraction && python -m pytest -q)
(cd transformation && python -m pytest -q)
python -m pytest -q -c database/pytest.ini database/tests
```

Database integration tests are skipped unless explicitly enabled and pointed at a scratch database ending in `_Test`; see [docs/TESTING.md](docs/TESTING.md). The extraction and transformation commands run from their component directories so their local modules resolve correctly.

## Run the Docker Compose stack (optional)

1. Copy `.env.example` to `.env` in the repository root.
2. Set strong, unique values for `DB_PASSWORD`, `POSTGRES_PASSWORD`, and `AIRFLOW_ADMIN_PASSWORD`. For this local compose stack, `DB_USER` must be `sa` because the SQL Server container initializes the built-in `sa` account.
3. From the `orchestration/` directory, load the repository-root `.env` explicitly:

```bash
cd orchestration
docker compose --env-file ../.env config
docker compose --env-file ../.env up -d
```

Airflow UI: <http://localhost:8080>. Sign in with `AIRFLOW_ADMIN_USERNAME` and `AIRFLOW_ADMIN_PASSWORD` from `.env`. PostgreSQL stores Airflow metadata; SQL Server hosts `WeatherDataWarehouse`.

To stop the stack, from `orchestration/` run:

```bash
docker compose --env-file ../.env down
```

The DAG is `orchestration/dags/weather_pipeline_dag.py`. Triggering it requires a working Docker stack, a populated project virtual environment at `/opt/project_venv`, and SQL Server connectivity; these runtime conditions have not yet been verified in this repository snapshot.

## Open items

- Verify Docker Compose startup and the full Airflow DAG against the actual container runtime.
- Define and add a Dockerfile if a reproducible custom application image is required.
- Add a CI workflow for automated checks.
- Execute database integration tests against a dedicated SQL Server test database.

## Data contract

See [docs/data_contract.md](docs/data_contract.md) for the raw JSON envelope, hourly arrays, units, validation guarantees, and downstream handoff.
