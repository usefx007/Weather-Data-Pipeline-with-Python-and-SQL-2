# Weather Data Pipeline with Python and SQL Server

**Digital Egypt Pioneers Initiative (DEPI) — Data Engineering Track**

A team-based data engineering project that extracts historical hourly weather observations from the Open-Meteo Historical Archive API, transforms them into validated datasets, loads them into Microsoft SQL Server, and exposes daily weather indicators for SQL and notebook-based analytics.

## Architecture

```mermaid
flowchart LR
    A[Open-Meteo Archive API] --> B[Raw JSON files]
    B --> C[Pandas cleaning and deduplication]
    C --> D[weather_staging.csv]
    D --> E[SQL Server: staging_weather]
    E --> F[SQL Server: weather_clean]
    F --> G[SQL Server: daily_summary]
    G --> H[SQL views and Jupyter analytics]
    I[Apache Airflow] -. schedules ETL .-> B
    I -. orchestrates .-> C
    I -. orchestrates .-> E
    J[(PostgreSQL: Airflow metadata)] --- I
```

**SQL Server is the weather data warehouse. PostgreSQL is used only for Airflow metadata in the Docker Compose environment.** Analytics are downstream of ETL and are not a task in the current main DAG.

## Technology stack

| Component | Technology |
|---|---|
| Extraction | Python, Requests, Open-Meteo Historical Archive API |
| Transformation | Pandas |
| Weather warehouse | Microsoft SQL Server 2022 (Express in Compose), T-SQL |
| Database connectivity | SQLAlchemy, pyodbc, Microsoft ODBC Driver 18 |
| Analytics | SQL views, CTEs, window functions, Jupyter, Matplotlib, Seaborn |
| Orchestration | Apache Airflow 2.10.4, LocalExecutor |
| Airflow metadata | PostgreSQL 15 |
| Containerization | Docker Compose |
| Testing | pytest |

## Pipeline stages

### 1. Data extraction

- Retrieves hourly temperature, relative humidity, precipitation, wind speed and weather codes for Cairo, Alexandria, Mansoura, Aswan and Port Said.
- Uses a rolling 30-day historical window with a five-day availability buffer.
- Implements retries, exponential backoff, Retry-After handling, payload validation and independent city processing.
- Archives original API responses in JSON files using atomic writes. No API key is required by the configured extraction endpoint.

### 2. Data cleaning and transformation

- Loads raw JSON snapshots into Pandas and normalizes timestamps to UTC.
- Deduplicates by `(city_key, time)`, retaining the latest extraction snapshot as a whole record and reporting conflicting measurements.
- Flags missing and invalid measurements; optionally interpolates short interior gaps (up to three hours by default) for temperature, humidity and wind speed only.
- Preserves missing precipitation and weather codes rather than imputing them.
- Retains lineage and quality flags in `weather_clean.csv`; produces `weather_staging.csv` for database ingestion, `dedup_conflicts.csv` and `quality_report.json`. Invalid timestamps can produce `quarantined_rows.csv`.

### 3. Database design and ingestion

The database is `WeatherDataWarehouse`. Its schema is defined in `database/sql/01_create_database.sql`, with five cities seeded by `02_seed_cities.sql`. Both scripts are designed to be re-runnable without dropping existing tables.

| Table | Purpose | Key / relationship |
|---|---|---|
| `dbo.cities` | City reference data and coordinates | PK `city_id`; unique `city_key` |
| `dbo.staging_weather` | Incoming CSV snapshot | PK `staging_id`; logical city mapping through `city_key` |
| `dbo.weather_clean` | Historical hourly measurements | FK `city_id`; unique `(city_id, recorded_at)` |
| `dbo.daily_summary` | Daily UTC aggregates | FK `city_id`; unique `(city_id, summary_date)` |
| `dbo.raw_weather` | Schema provision for raw JSON payloads | FK `city_id`; JSON validity check |

The extraction code currently writes raw JSON to disk. The SQL `raw_weather` table exists in the DDL but is not populated by the reviewed main ETL path. Staging has no foreign key or business-key uniqueness constraint in the base schema; an optional hardening script is provided separately.

```mermaid
erDiagram
    cities ||--o{ weather_clean : city_id
    cities ||--o{ daily_summary : city_id
    cities ||--o{ raw_weather : city_id
    cities ||..o{ staging_weather : "logical city_key"
```

The loading modules validate CSV structure, keys, timestamps and measurements before ingestion. The CLI replaces the staging snapshot and then processes it incrementally into the clean history using separate T-SQL UPDATE and INSERT statements (not PostgreSQL ON CONFLICT or SQL Server MERGE).

| Incoming row relative to existing city/hour | Action |
|---|---|
| New key | Insert |
| Identical measurements, including NULL-safe comparisons | Leave unchanged |
| Different measurements with newer extraction timestamp | Update |
| Different measurements with older extraction timestamp | Skip as stale |
| Different measurements with equal extraction timestamp | Report conflict and keep target by default; optional error policy |

Each writing stage uses a transaction and a transaction-scoped SQL Server application lock (`sp_getapplock`). The clean table has foreign keys, uniqueness and measurement CHECK constraints. Indexes support city/time and date lookups. Validation gates stop dependent processing when checks fail.

Daily summaries calculate average/minimum/maximum temperature, average humidity, total precipitation and average wind speed by city and UTC date. Only new or changed summary rows are written. The incremental clean and summary stages are designed to be idempotent; staging itself is a snapshot replacement, not a no-write operation.

See [database documentation](database/README.md), [ERD](docs/ERD.md) and [testing notes](docs/TESTING.md).

### 4. Analytics

`analytics/analytics.sql` defines nine SQL Server views covering daily average/min/max temperature, seven-day moving averages, daily precipitation and precipitation statistics, humidity rankings, day-over-day changes, monthly trends and hottest/coldest days. The notebook `weather_analysis.ipynb` provides analysis and visualization using the warehouse. Docker initialization creates the views automatically; run the notebook separately after populating `daily_summary`.

### 5. Workflow orchestration

The main DAG is `weather_pipeline_dag`, scheduled `@daily`, with catchup disabled, one active run at a time, two retries, a five-minute initial retry delay and exponential backoff capped at 15 minutes. It uses BashOperator tasks and logging callbacks.

```text
extract_weather_data
  -> transform_and_clean_data
  -> load_staging
  -> validate_staging
  -> incremental_load
  -> validate_clean
  -> daily_summary
  -> validate_final
```

Docker Compose defines Airflow webserver, scheduler and initialization services, PostgreSQL for Airflow metadata, SQL Server for weather data and a SQL Server initialization service. The scheduler starts only after successful database and Airflow initialization.

## Quick start (Docker — recommended)

Requires Docker Engine/Desktop with Compose v2, Linux x86-64 container support, Internet access, and sufficient resources (at least 8 GB allocated RAM recommended for this local stack). Do not run this stack on a production server as-is.

1. Copy `.env.example` to `.env` in the repository root (`cp .env.example .env` on Bash; `Copy-Item .env.example .env` on PowerShell).
2. Edit `.env` and set **three different nonempty passwords**: `DB_PASSWORD` (SQL Server strong password, at least 8 characters and three character classes), `POSTGRES_PASSWORD`, and `AIRFLOW_ADMIN_PASSWORD`. For simplest Compose parsing, use letters, numbers and safe punctuation, or use single-quoted dotenv values for literal dollar signs. The SQL Server container uses the `sa` login for local demonstration only. Set a random webserver secret key for shared use; do not expose the ports to the Internet.
3. Run from the repository root:

```bash
docker compose config --quiet
docker compose up -d --build
docker compose ps -a
```

Open <http://localhost:8080> and log in using the configured Airflow credentials. `mssql-init` and `airflow-init` should exit with code 0; the other four services should stay running. The DAG is unpaused on first creation and schedules its latest completed daily interval; check Airflow before manually triggering it, since a run may already be queued. See [operations and verification](orchestration/README.md) for logs, SQL queries and troubleshooting. Docker startup has not been executed in the development sandbox.

## Repository structure

```text
├── compose.yaml             # Root entry point
├── Dockerfile               # Airflow + separate ETL Python environment
├── .env.example
├── extraction/              # API client and tests
├── transformation/          # Cleaning and tests
├── database/                # SQL Server schema, loading, validation and tests
├── analytics/               # SQL views and notebook
├── orchestration/           # DAG, batch adapter, init scripts and tests
├── data/raw/                # Original sample snapshots for local testing
└── docs/                    # Data contract, ERD, test and upgrade reports
```

## Local setup and execution

Prerequisites: Python 3.10+, Git, a reachable SQL Server instance, Microsoft ODBC Driver 18 for SQL Server, and SSMS or sqlcmd. Docker is optional for local execution.

```bash
git clone https://github.com/usefx007/Weather-Data-Pipeline-with-Python-and-SQL.git
cd Weather-Data-Pipeline-with-Python-and-SQL
python -m venv .venv
```

Activate the environment (`.\.venv\Scripts\Activate.ps1` in PowerShell or `source .venv/bin/activate` on Linux/macOS), then install dependencies:

```bash
pip install -r extraction/requirements.txt
pip install -r transformation/requirements.txt
pip install -r database/requirements.txt
pip install -r analytics/requirements.txt
```

### Extract and transform

```bash
python extraction/extract_weather.py
python transformation/pipeline.py
```

### Initialize SQL Server

Run `database/sql/01_create_database.sql` followed by `02_seed_cities.sql` in SSMS, using a login with the necessary setup permissions.

Create `.env` at the repository root from `.env.example`. Example for local Windows authentication:

```dotenv
DB_SERVER=localhost
DB_PORT=1433
DB_NAME=WeatherDataWarehouse
DB_AUTH=windows
DB_DRIVER=ODBC Driver 18 for SQL Server
DB_ENCRYPT=yes
DB_TRUST_SERVER_CERTIFICATE=yes
```

For SQL authentication, use `DB_AUTH=sql` and supply `DB_USER` and `DB_PASSWORD` securely. Do not commit credentials. For shared or production servers, configure a trusted certificate and set `DB_TRUST_SERVER_CERTIFICATE=no`.

### Load and validate

```bash
cd database
python -m src.run_pipeline --stage load-staging --csv ../data/processed/weather_staging.csv
python -m src.run_pipeline
cd ..
```

The second command validates staging, loads clean history, validates clean data, builds daily summaries and performs final validation. Individual stages are available through `python -m src.run_pipeline --help`.

### Analyze

Run `analytics/analytics.sql` against the populated warehouse using SSMS, then launch the notebook:

```bash
cd analytics
jupyter notebook weather_analysis.ipynb
```

### Airflow and Docker Compose

Use the root-level [quick start](#quick-start-docker--recommended). The original Compose file under `orchestration/` has been replaced by `compose.yaml` at the root. The image creates `/opt/project_venv` and installs the SQL Server ODBC driver at build time. Named volumes retain SQL Server, PostgreSQL, Airflow logs and per-run data. Do not mount a volume over `/opt/project_venv`.

The DAG runs once per day at UTC midnight using a 30-day rolling archive window ending five days before the run's interval end. A failed city extraction prevents the batch from reaching SQL Server. Each attempt writes its own raw snapshots and processed files; manifests select only the successful current attempt. The SQL Server history continues to grow beyond 30 days through incremental loads. No real-time forecast feed or dashboard is added in this upgrade.

See [upgrade report](docs/DOCKER_AUTOMATION_UPGRADE.md) for tests and runtime limitations.

## Data quality and testing

The five included raw snapshots are sample data; the automation test transforms them into 3,600 unique city/hour rows. This is an offline sample, not a live database row count.

Run test suites separately from their respective member folders:

```bash
# Member 1 and Member 2 (run separately in each folder)
python -m pytest -v

# database
pip install -r requirements-dev.txt
python -m pytest -v
```

Member 3's committed testing report records **55 offline tests passed and 19 database integration tests skipped** in a sandbox without SQL Server. Live database integration tests require a configured test warehouse and `RUN_DB_TESTS=1`; follow `docs/TESTING.md`. This upgrade does not certify live SQL Server or Airflow execution. See the upgrade report for the latest offline test results.

## Team responsibilities

| Workstream | Deliverables |
|---|---|
| Member 1 — Extraction | API client, configuration, JSON archives, tests |
| Member 2 — Transformation | Cleaning, deduplication, staging CSV, quality report |
| Member 3 — Database Engineering (Yousef Ali) | SQL Server schema, ERD, ingestion, validation, incremental loading and daily summaries |
| Member 4 — Analytics | SQL views and analysis notebook |
| Member 5 — Orchestration | Airflow DAG and Docker Compose |
| Testing and documentation | Integration support, project documentation and presentation |

## Documentation and scope

- `docs/data_contract.md` describes the upstream JSON contract. Its PostgreSQL references and proposed staging DDL are historical and must be reconciled with the implemented SQL Server schema.
- Member 2's README also contains outdated PostgreSQL terminology; the staging CSV is consumed by SQL Server.
- No CI/CD workflow, external SLA alerting, OpenWeatherMap integration or standalone interactive dashboard is established by the reviewed repository files.
- This project is educational work for the DEPI Data Engineering track. No explicit software license file is included in the reviewed snapshot.
