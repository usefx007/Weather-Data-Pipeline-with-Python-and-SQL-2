# Workflow Orchestration

Apache Airflow coordinates the extraction, transformation, and SQL Server loading stages through `weather_pipeline_dag`. The local stack is described by `docker-compose.yml`. PostgreSQL 15 is included only as Airflow's metadata database; the weather warehouse is Microsoft SQL Server 2022.

## Services defined in Compose

| Service | Purpose |
|---|---|
| `airflow-webserver` | Airflow UI and API on port 8080 |
| `airflow-scheduler` | Runs scheduled DAG tasks using `LocalExecutor` |
| `airflow-init` | Migrates Airflow metadata and creates the configured UI administrator |
| `postgres` | Airflow metadata database only |
| `mssql` | SQL Server instance hosting `WeatherDataWarehouse` |
| `mssql-init` | Executes the SQL Server create/seed scripts at startup |

The DAG runs extraction, transformation, then the database staging, validation, incremental load, daily summary, and final validation stages. It expects the project Python environment at `/opt/project_venv/bin/python`; the compose file mounts that named volume but does not build or populate it. The environment setup therefore remains an operator prerequisite.

## Configure secrets

From the repository root, copy `.env.example` to `.env`. Replace all `CHANGE_ME_...` values with strong unique secrets. For this compose stack, `DB_USER` must be `sa`, and `DB_PASSWORD` is used as the SQL Server `sa` password and the application's SQL login password. Set distinct values for `POSTGRES_PASSWORD` and `AIRFLOW_ADMIN_PASSWORD`.

Compose does not automatically search the parent directory for `.env`. Always pass the root file explicitly from this directory:

```bash
cd orchestration
# Validate interpolation and rendered configuration (does not start containers)
docker compose --env-file ../.env config
# Start the services
docker compose --env-file ../.env up -d
```

Missing required credentials cause Compose interpolation to fail with a message naming the missing variable. The SQL Server initialization command also checks its credentials before invoking `sqlcmd`.

Open <http://localhost:8080> and sign in using `AIRFLOW_ADMIN_USERNAME` and `AIRFLOW_ADMIN_PASSWORD` from the root `.env`.

## DAG and paths

```text
orchestration/
├── dags/
│   └── weather_pipeline_dag.py
├── plugins/
└── docker-compose.yml
```

The DAG uses these repository paths inside the mounted project directory:

- `extraction/` — extraction task
- `transformation/` — transformation task
- `database/` — SQL Server load and validation tasks
- `data/processed/weather_staging.csv` — staging CSV passed to the database stage

The compose file mounts `orchestration/dags/` into Airflow's DAG directory and the repository root at `/opt/project`.

## Operations

```bash
# From orchestration/
docker compose --env-file ../.env ps
docker compose --env-file ../.env logs -f airflow-scheduler
docker compose --env-file ../.env down
```

To inspect SQL Server from inside its container, use `sqlcmd` with the credentials configured in `.env` (do not put passwords in shell history or documentation).

## Verification status and open items

The presence of `docker-compose.yml` does not mean the stack has been started or the DAG has been executed. Runtime verification is still required on a machine with Docker, SQL Server-compatible container support, and a populated `/opt/project_venv` volume. This repository does not contain a Dockerfile or CI/CD workflow; both remain open items.
