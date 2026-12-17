<div align="center">

# Plataforma de Datos de Telecomunicaciones de Ecuador (ARCOTEL)

**Lakehouse End-to-End a costo $0, Data Vault 2.0 y MLOps sobre Databricks Unity Catalog**

[![Language: English](https://img.shields.io/badge/Language-English-1F6FEB?style=flat-square)](README.md)
[![Idioma: Español](https://img.shields.io/badge/Idioma-Espa%C3%B1ol-0A66C2?style=flat-square)](#)
[![Python 3.12](https://img.shields.io/badge/Python-3.12-3776AB?style=flat-square&logo=python&logoColor=white)](https://www.python.org/)
[![dbt-core 1.10](https://img.shields.io/badge/dbt--core-1.10-FF694B?style=flat-square&logo=dbt&logoColor=white)](https://docs.getdbt.com/)
[![AutomateDV](https://img.shields.io/badge/AutomateDV-Data%20Vault%202.0-6E40C9?style=flat-square)](https://automate-dv.readthedocs.io/)
[![Databricks Unity Catalog](https://img.shields.io/badge/Databricks-Unity%20Catalog%20%2B%20Delta-FF3621?style=flat-square&logo=databricks&logoColor=white)](https://www.databricks.com/)
[![GitHub Actions](https://img.shields.io/badge/CI%2FCD-GitHub%20Actions-2088FF?style=flat-square&logo=githubactions&logoColor=white)](.github/workflows/ci_pr.yml)

[Arquitectura](#-arquitectura) • [Unity Catalog y Ambientes](#-arquitectura-3-niveles-unity-catalog-y-ambientes) • [Aspectos Destacados](#-aspectos-de-ingeniería-destacados) • [Hoja de Ruta](#-hoja-de-ruta-y-estado) • [Inicio Rápido](#-inicio-rápido) • [Contribución](#-guía-de-contribución)

</div>

---

## Descripción General

Este repositorio implementa una plataforma **End-to-End de Ingeniería de Datos, Analítica y MLOps a costo cero ($0)** sobre las estadísticas públicas oficiales de telecomunicaciones de **ARCOTEL (Ecuador)** (*Agencia de Regulación y Control de las Telecomunicaciones*), abarcando más de 17 años de series históricas mensuales desde **2008**.

Automatiza el descubrimiento web dinámico de reportes Excel mensuales, procesa cabeceras jerárquicas multinivel combinadas en memoria hacia archivos Parquet comprimidos con Snappy, persiste un **Persistent Staging Area (PSA)** inmutable con particionamiento Hive en **Databricks Unity Catalog Volumes**, y refina los datos mediante una arquitectura **Medallón + Data Vault 2.0** con **dbt-core** y **AutomateDV** para alimentar tableros en **Power BI** y modelos predictivos con **MLflow**.

---

## Arquitectura

```mermaid
flowchart LR
    A["Portal Web ARCOTEL<br/>(Reportes Excel Mensuales)"] --> B["Ingesta Python<br/>Scraper + Parser Multinivel"]
    B -->|"Files API (PUT)<br/>Parquet Particionado Hive"| C["Unity Catalog Volume<br/>psa_arcotel.files"]
    C -->|"databricks-sql-connector<br/>read_files()"| D["Tablas Delta PSA (1:1)<br/>psa_arcotel.*"]
    D -->|"Vistas dbt + 28 Tests<br/>Parseo de Fechas y Despivoteo"| E["Capa Bronze<br/>bronze_arcotel.raw_*"]
    E -->|"AutomateDV<br/>Hashes Binarios SHA-256"| F["Silver Raw Vault<br/>silver_rv.*"]
    F -->|"Reglas de Negocio y PITs"| G["Silver Business Vault<br/>silver_bv.*"]
    G -->|"Esquema Estrella y Features"| H["Gold Marts<br/>gold_sma.*"]
    H --> I["Power BI y MLflow / FastAPI"]
```

---

## Arquitectura 3-Niveles Unity Catalog y Ambientes

Al operar sobre **Databricks Free Edition** con **Unity Catalog** (`catalog.schema.table`), el aislamiento de ambientes sigue el estándar empresarial **catálogo por ambiente (`catalog-per-environment`)** con **separación estricta de ownership por esquema**:

| Ambiente | Target dbt | Catálogo Unity Catalog | Fuente PSA (`sources.yml`) | Disparador |
| :--- | :--- | :--- | :--- | :--- |
| **Desarrollo** | `dev` | `ec_telecom_dev` | `ec_telecom_dev.psa_arcotel` | Pruebas interactivas locales |
| **Calidad (CI)** | `qas` | `ec_telecom_qas` | `ec_telecom_prd.psa_arcotel` | Gate automático en Pull Request hacia `main` (sin duplicar descargas) |
| **Producción** | `prd` | `ec_telecom_prd` | `ec_telecom_prd.psa_arcotel` | Merge a `main` y ejecución mensual programada |

Dentro de cada catálogo `ec_telecom_<env>`, los esquemas son idénticos y tienen un único dueño de escritura:

| Esquema | Dueño | Materialización | Responsabilidad |
| :--- | :--- | :--- | :--- |
| `psa_arcotel` | Pipeline Python | UC Volume + Tablas Delta | Archivo inmutable Parquet particionado (`year=YYYY/month=MM/day=DD/`) y tablas Delta crudas 1:1 |
| `bronze_arcotel` | dbt | Vistas (`raw_sma_*`) | Limpieza técnica, parseo de fechas ANSI-safe, filtrado de pies de página, despivoteo y separación de métricas nacionales |
| `silver_rv` | dbt + AutomateDV | Vistas (`v_stg_*`) y Delta Incremental | Raw Vault empresarial (`hub_*`, `link_*`, `sat_*`) transversal entre dominios |
| `silver_bv` | dbt + AutomateDV | Tablas Delta | Business Vault (`as_of_date_*`, `pit_*`, `bsat_*`) con reglas de negocio reutilizables |
| `gold_sma` | dbt | Tablas Delta | Esquema Estrella (`dim_*`, `fct_*`) para Power BI y tablas de features `ml_*` |
| `dq` | dbt | Vistas y Tests Singulares | Auditorías de integridad de negocio y continuidad temporal |

---

## Aspectos de Ingeniería Destacados

- **Scraping Dinámico Metadata-Driven ([config/sources.yml](config/sources.yml)):** Descubre enlaces `.xlsx` directamente desde el DOM de WordPress (sin asumir URLs por fecha) y decodifica enlaces envueltos por el visor de Office (`view.officeapps.live.com`).
- **Parser Excel Multinivel en Memoria ([pipelines/arcotel/parser.py](pipelines/arcotel/parser.py)):** Detecta dinámicamente la fila de cabecera, aplana encabezados combinados de 2 niveles, sanea tipos mixtos para Arrow/Parquet, normaliza columnas a `snake_case` y agrega metadatos de auditoría (`load_date`, `record_source`, `source_file`).
- **Unity Catalog Volumes + Files API ([pipelines/arcotel/databricks_uploader.py](pipelines/arcotel/databricks_uploader.py)):** Migrado desde DBFS legado (`/FileStore`) hacia Unity Catalog Volumes vía `PUT /api/2.0/fs/files/Volumes/...`, con idempotencia vía `HEAD` y fallback local (`--local`) 100% Zero-Cloud.
- **Registro Automático Delta ([pipelines/arcotel/delta_registrar.py](pipelines/arcotel/delta_registrar.py)):** Usa `databricks-sql-connector` y `read_files(..., format => 'parquet')` para registrar las tablas Delta del PSA directamente desde CLI y GitHub Actions sin depender de notebooks manuales.
- **Manejo de Anomalías Reales de Datos:**
  - [macros/parse_arcotel_date.sql](macros/parse_arcotel_date.sql) normaliza cierres anuales de ARCOTEL (`'2008'` $\rightarrow$ `2008-12-01`), meses compactos (`'Ene2026'`), variantes de 4 letras (`'Sept 2023'`) y formatos ISO usando `TRY_TO_DATE` compatible con `ansi_mode`.
  - Las vistas Bronze filtran las filas residuales de pie de página (oficios de CNT), separan indicadores nacionales (`raw_sma_metricas_nacionales`) para evitar duplicación y corrigen de forma explícita y auditable el typo oficial de ARCOTEL (`'Ene 2107'` $\rightarrow$ `2017-01-01`) preservando `periodo_raw`.
- **CI/CD Zero-Cloud ([.github/workflows/ci_pr.yml](.github/workflows/ci_pr.yml)):** Valida convención de nombres de rama, Conventional Commits (`pre-commit`), `flake8`, suite unitaria `pytest` (`13` tests sin nube), `dbt parse` y gate aislado `dbt build --target qas`.

---

## Hoja de Ruta y Estado

| Fase | Alcance | Estado |
| :--- | :--- | :--- |
| **Fase 0** | Cimientos del repositorio, Trunk-Based Git, `pre-commit`, Docker, perfiles `dbt` | ✅ Completada |
| **Fase 1** | Scraper ARCOTEL metadata-driven, parser Excel multinivel, Parquet y tests unitarios | ✅ Completada |
| **Fase 2** | Unity Catalog PSA en Databricks Free Edition, `parse_arcotel_date`, vistas Bronze (`32/32` checks dbt) y **Silver Raw Vault (AutomateDV)** | 🔄 En progreso *(Bronze listo; sigue Raw Vault)* |
| **Fase 3** | Silver Business Vault (`as_of_date`, `pit_*`, `bsat_*`, `dq`) | ⏳ Planificada |
| **Fase 4** | Capa Gold Esquema Estrella (`dim_*`, `fct_*`, `ml_features_sma`) e integración Power BI | ⏳ Planificada |
| **Fase 5** | Pronósticos de series temporales (Prophet / XGBoost), tracking en MLflow y API FastAPI | ⏳ Planificada |

---

## Inicio Rápido

### Prerrequisitos
- **Python 3.12+** (recomendado con [`uv`](https://docs.astral.sh/uv/)) o **Docker**
- Cuenta en **Databricks Free Edition** con Personal Access Token (PAT) y Serverless SQL Warehouse HTTP Path *(opcional — soporta modo local `--local` Zero-Cloud)*

### Configuración Local

```bash
# 1. Clonar el repositorio
git clone https://github.com/jhoandavidpll/ec-telecom-data-platform.git
cd ec-telecom-data-platform

# 2. Crear entorno virtual e instalar dependencias (con uv)
uv venv .venv --python 3.12
source .venv/bin/activate
uv pip install -r requirements.txt

# 3. Activar Git hooks (Conventional Commits y validación YAML/espacios)
pre-commit install --hook-type commit-msg --hook-type pre-commit

# 4. Configurar variables de entorno
cp .env.example .env
# Completar DATABRICKS_HOST, DATABRICKS_HTTP_PATH y DATABRICKS_TOKEN en .env

# 5. Instalar paquetes de dbt (automate_dv, dbt_utils)
dbt deps --profiles-dir docker
```

### Comandos Frecuentes

```bash
# Ejecutar pruebas unitarias (100% Zero-Cloud)
pytest tests/ -v

# Ejecutar ingesta en modo local (Parquet Zero-Cloud con particionamiento Hive)
python -m pipelines.arcotel.main --env dev --local

# Ejecutar ingesta completa a Databricks Unity Catalog Volume + tablas Delta PSA
python -m pipelines.arcotel.main --env dev

# Exportar .env antes de correr dbt en local (dbt no carga .env automáticamente)
set -a && source .env && set +a

# Verificar conectividad a Databricks (catalog: ec_telecom_dev)
dbt debug --profiles-dir docker --target dev

# Construir y probar la capa Bronze
dbt build --select tag:layer:bronze --profiles-dir docker --target dev

# Previsualizar resultados Bronze directo desde la terminal
dbt show --select raw_sma_lineas_servicio --limit 10 --profiles-dir docker --target dev

# Generar y visualizar documentación interactiva + linaje
dbt docs generate --profiles-dir docker --target dev
dbt docs serve --profiles-dir docker
```

### Ejecución con Docker (Opcional)

```bash
docker build -t ec-telecom-platform .

# Ingesta local dentro del contenedor
docker run --rm -v "$(pwd)/data:/usr/app/telecom_platform/data" ec-telecom-platform \
  python -m pipelines.arcotel.main --env dev --local

# Validar sintaxis del proyecto dbt
docker run --rm --env-file .env ec-telecom-platform \
  dbt parse --profiles-dir docker
```

---

## Estructura del Repositorio

```text
ec-telecom-data-platform/
├── .github/workflows/
│   ├── ci_pr.yml                          # Gates de calidad en PR (ramas, flake8, pytest, dbt parse y QAS)
│   └── monthly_pipeline.yml               # Orquestador mensual (ingesta PSA + dbt build)
├── config/
│   └── sources.yml                        # Catálogo metadata-driven de fuentes ARCOTEL
├── databricks_notebooks/
│   └── 01_register_bronze_delta.py        # Notebook espejo para registro Delta PSA en Databricks
├── docker/
│   └── profiles.yml                       # Perfiles dbt Databricks (ec_telecom_{dev,qas,prd})
├── macros/
│   ├── clean_null_or_empty.sql            # Limpieza reutilizable de nulos y cadenas vacías
│   ├── custom_schema.sql                  # Resolución limpia de esquemas bajo catálogo por ambiente
│   └── parse_arcotel_date.sql             # Parseo ANSI-safe de períodos ARCOTEL -> DATE
├── models/
│   ├── sources/sources.yml                # Declaración de tablas Delta PSA en Unity Catalog
│   ├── bronze/sma/                        # 4 vistas Bronze (raw_sma_*) + 28 tests en schema.yml
│   ├── silver/sma/{rv,bv}/                # Data Vault 2.0 Raw Vault y Business Vault
│   ├── gold/sma/                          # Esquema Estrella y tablas de features ML
│   └── dq/                                # Auditorías de calidad de datos
├── pipelines/arcotel/
│   ├── scraper.py                         # Scraping dinámico DOM y decodificación Office Viewer
│   ├── parser.py                          # Parser Excel multinivel y serialización Parquet Snappy
│   ├── databricks_uploader.py             # Carga a Unity Catalog Volumes (Files API) + fallback local
│   ├── delta_registrar.py                 # Registro automático de tablas Delta PSA (databricks-sql-connector)
│   └── main.py                            # Orquestador CLI
├── tests/                                 # Pruebas unitarias pytest Zero-Cloud
├── dbt_project.yml
├── Dockerfile
├── README.md                              # Documentación en Inglés (por defecto)
└── README.es.md                           # Documentación en Español
```

---

## Guía de Contribución

Este proyecto sigue **Trunk-Based Development**, convención de ramas (`<type>/<user>/issue-<N>-<descripcion-corta>`) y **Conventional Commits** con scope. Consulta [CONTRIBUTING.md](CONTRIBUTING.md) para el detalle completo.
