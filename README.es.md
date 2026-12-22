<div align="center">

# Plataforma de Datos de Telecomunicaciones de Ecuador (ARCOTEL)

**Lakehouse End-to-End, Data Vault 2.0 y MLOps sobre Databricks Unity Catalog**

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
    D -->|"Vistas dbt + 28 Tests<br/>Fechas y Redondeo BIGINT"| E["Capa Bronze<br/>bronze_arcotel.raw_*"]
    E -->|"AutomateDV 0.11.5<br/>Hashes Binarios SHA-256"| F["Silver Raw Vault<br/>silver_glb_rv + silver_sma_rv"]
    F -->|"Auditoría PIT y KPIs<br/>Market Share, MoM/YoY"| G["Silver Business Vault<br/>silver_glb_bv + silver_sma_bv"]
    G -->|"Gates DQ en 2 Niveles"| DQ["Calidad de Datos<br/>dq.*"]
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
| `bronze_arcotel` | dbt | Vistas (`raw_sma_*`) y Seeds | Limpieza técnica (`parse_arcotel_date`, `clean_arcotel_bigint`), filtrado de pies de página, despivoteo, separación de métricas nacionales y seeds versionados |
| `silver_glb_rv` | dbt + AutomateDV | Vistas y Delta Incremental | Raw Vault global transversal entre dominios (`hub_operadora`, `hub_periodo`, `sat_operadora_marca`) |
| `silver_glb_bv` | dbt + AutomateDV | Tablas Delta | Business Vault global (`as_of_date_mensual`, `pit_operadora_mensual` para auditoría temporal de marcas) |
| `silver_sma_rv` | dbt + AutomateDV | Vistas (`v_stg_*`) y Delta Incremental | Raw Vault del dominio SMA (`hub_servicio`, `hub_modalidad`, `hub_tecnologia`, `link_lineas_*`, `sat_*`) |
| `silver_sma_bv` | dbt + AutomateDV | Tablas Delta | Business Vault SMA (`bsat_sma_operadora_mensual`, `bsat_sma_tecnologia_adopcion`, `bsat_sma_modalidad_mix`) |
| `dq` | dbt | Vistas y Tests en 2 Niveles | Reconciliación cruzada entre archivos, suma de market share ≈ 100% y continuidad mensual |
| `gold_sma` | dbt | Tablas Delta | Esquema Estrella (`6` `dim_*`, `4` `fct_*`) para Power BI y `ml_features_sma` sin data leakage |

---

## Aspectos de Ingeniería Destacados

- **Scraping Dinámico Metadata-Driven ([config/sources.yml](config/sources.yml)):** Descubre enlaces `.xlsx` directamente desde el DOM de WordPress, decodifica enlaces del visor de Office (`view.officeapps.live.com`) y selecciona el corte más reciente real parseando `(año, mes)` (`ArcotelScraper.select_latest_link()`) sin depender del orden del DOM.
- **Parser Excel Multinivel en Memoria ([pipelines/arcotel/parser.py](pipelines/arcotel/parser.py)):** Detecta dinámicamente la fila de cabecera, aplana encabezados combinados de 2 niveles, sanea tipos mixtos para Arrow/Parquet, normaliza columnas a `snake_case` y agrega metadatos de auditoría (`load_date`, `record_source`, `source_file`).
- **Unity Catalog Volumes + Files API ([pipelines/arcotel/databricks_uploader.py](pipelines/arcotel/databricks_uploader.py)):** Migrado desde DBFS legado (`/FileStore`) hacia Unity Catalog Volumes vía `PUT /api/2.0/fs/files/Volumes/...`, con idempotencia vía `HEAD` y fallback local (`--local`) 100% Zero-Cloud.
- **Registro Automático Delta ([pipelines/arcotel/delta_registrar.py](pipelines/arcotel/delta_registrar.py)):** Usa `databricks-sql-connector` y `read_files(..., format => 'parquet')` para registrar las tablas Delta del PSA directamente desde CLI y GitHub Actions sin depender de notebooks manuales.
- **Manejo de Anomalías Reales y Auditoría de Datos:**
  - [macros/parse_arcotel_date.sql](macros/parse_arcotel_date.sql) normaliza cierres anuales de ARCOTEL (`'2008'` $\rightarrow$ `2008-12-01`), meses compactos (`'Ene2026'`), variantes de 4 letras (`'Sept 2023'`) y formatos ISO usando `TRY_TO_DATE` compatible con `ansi_mode`.
  - [macros/clean_arcotel_bigint.sql](macros/clean_arcotel_bigint.sql) redondea decimales de fórmulas Excel y ruido IEEE 754 (`HALF_UP`) a `BIGINT` en conteos de líneas y población nacional, conservando `DOUBLE` en tasas de densidad.
  - Las vistas Bronze filtran filas residuales de pie de página (oficios de CNT), separan indicadores nacionales (`raw_sma_metricas_nacionales`) para evitar duplicación y corrigen de forma auditable el typo oficial de ARCOTEL (`'Ene 2107'` $\rightarrow$ `2017-01-01`) preservando `periodo_raw`.
- **Data Vault 2.0 Empresarial y Auditoría Temporal de Marcas (`AutomateDV 0.11.5`):**
  - Hashes nativos **SHA-256 `BINARY`** de 32 bytes (`UNHEX(SHA2(..., 256))`), Hubs globales multi-fuente (`silver_glb_rv`) separados del Raw Vault de dominio (`silver_sma_rv`), y columnas `source_file`/`periodo_raw` fuera del `hashdiff` para evitar falsos cambios históricos en cargas mensuales.
  - **Auditoría Point-In-Time (PIT) de marcas y control societario** (`seed_operadora_marca_historia` $\rightarrow$ `sat_operadora_marca` $\rightarrow$ `pit_operadora_mensual`) que documenta los rebrandings reales de Ecuador (*as-was* y *as-is*): `CONECEL` (`Porta` $\rightarrow$ `Claro` en feb 2011) y `OTECEL` (`Movistar / Tuenti` [Telefónica] $\rightarrow$ adquisición Millicom en oct 2025 $\rightarrow$ rebranding nacional a `Tigo` en oct 2026).
  - **Gates de Calidad DQ en 2 Niveles (`models/dq/`):** reconcilia totales entre los 3 Excels independientes de ARCOTEL (`1.1.1`, `1.1.2`, `1.1.3`), detectando 5 discrepancias reales de origen como `WARN` auditable (`<= 2%`) mientras bloquea fallos críticos (`> 2%`) como `ERROR`, además de validar suma de market share ≈ 100% y continuidad mensual.
- **Capa Gold Esquema Estrella y Feature Store ML sin Leakage (`models/gold/sma/`):**
  - `6` dimensiones (`dim_fecha`, `dim_operadora` *as-is*, `dim_operadora_historia` SCD2 *as-was*, `dim_servicio`, `dim_modalidad`, `dim_tecnologia` con clasificación 2G/3G/4G/5G) + `4` tablas de hechos (`fct_lineas_activas_*`, `fct_resumen_mensual_sma`) construidas estrictamente desde Silver para consumo directo en Power BI.
  - `ml_features_sma`: tabla de features de series temporales con lags (`1m/3m/6m/12m`), medias móviles estrictamente pasadas (`ROWS BETWEEN N PRECEDING AND 1 PRECEDING` sin data leakage), estacionalidad trigonométrica (`sin_mes`/`cos_mes`), mix comercial/tecnológico e indicadores macro.
- **CI/CD Automatizado y Aislamiento por Ambientes (`.github/workflows/`):**
  - [ci_pr.yml](.github/workflows/ci_pr.yml): valida nombres de rama, Conventional Commits (`pre-commit`), `flake8`, suite unitaria `pytest` (`14` tests sin nube), `dbt parse` y `dbt build --target qas` (`environment: qas`).
  - [cd_prd.yml](.github/workflows/cd_prd.yml): despliega automáticamente `dbt build --target prd` (`environment: prd`) en cada merge a `main` con control de concurrencia sin cancelación.
  - [monthly_pipeline.yml](.github/workflows/monthly_pipeline.yml): ingesta mensual programada de ARCOTEL + `dbt build --target prd` (también ejecutable bajo demanda vía `workflow_dispatch`).

---

## Hoja de Ruta y Estado

| Fase | Alcance | Estado |
| :--- | :--- | :--- |
| **Fase 0** | Cimientos del repositorio, Trunk-Based Git, `pre-commit`, Docker, perfiles `dbt` | ✅ Completada |
| **Fase 1** | Scraper ARCOTEL metadata-driven, parser Excel multinivel, Parquet y tests unitarios | ✅ Completada |
| **Fase 2** | Unity Catalog PSA, `parse_arcotel_date`, `clean_arcotel_bigint`, vistas Bronze y **Silver Raw Vault (`silver_glb_rv` + `silver_sma_rv`)** | ✅ Completada |
| **Fase 3** | **Silver Business Vault (`pit_operadora_mensual` auditoría de marca, `bsat_sma_*`), gates DQ (`257/257` checks dbt) y `cd_prd.yml` automático** | ✅ Completada |
| **Fase 4** | **Capa Gold Esquema Estrella (`6` `dim_*`, `4` `fct_*`, `ml_features_sma` sin leakage) listo para Power BI** | ✅ Completada |
| **Fase 5** | Pronósticos de series temporales (Prophet / XGBoost), tracking en MLflow y API FastAPI | ⏳ Siguiente |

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

# Construir y probar todo el DAG (Seeds + Bronze + Silver RV/BV + DQ)
dbt build --profiles-dir docker --target dev

# O ejecutar por capa usando tags canónicos
dbt build --select tag:layer:bronze --profiles-dir docker --target dev
dbt build --select tag:layer:silver_rv --profiles-dir docker --target dev
dbt build --select tag:layer:silver_bv --profiles-dir docker --target dev
dbt build --select tag:layer:dq --profiles-dir docker --target dev
dbt build --select tag:layer:gold --profiles-dir docker --target dev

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
│   ├── cd_prd.yml                         # Despliegue automático dbt a PRD al hacer merge a main
│   └── monthly_pipeline.yml               # Orquestador mensual (ingesta PSA + dbt build)
├── config/
│   └── sources.yml                        # Catálogo metadata-driven de fuentes ARCOTEL
├── databricks_notebooks/
│   └── 01_register_bronze_delta.py        # Notebook espejo para registro Delta PSA en Databricks
├── docker/
│   └── profiles.yml                       # Perfiles dbt Databricks (ec_telecom_{dev,qas,prd})
├── macros/
│   ├── clean_arcotel_bigint.sql           # Redondeo HALF_UP a BIGINT eliminando ruido flotante Excel
│   ├── clean_null_or_empty.sql            # Limpieza reutilizable de nulos y cadenas vacías
│   ├── custom_schema.sql                  # Resolución limpia de esquemas bajo catálogo por ambiente
│   └── parse_arcotel_date.sql             # Parseo ANSI-safe de períodos ARCOTEL -> DATE
├── seeds/
│   ├── seed_operadora_marca_historia.csv  # Catálogo histórico versionado de marcas y grupos controladores
│   └── schema.yml                         # Tests de integridad del seed
├── models/
│   ├── sources/sources.yml                # Declaración de tablas Delta PSA en Unity Catalog
│   ├── bronze/sma/                        # 4 vistas Bronze (raw_sma_*) + 28 tests en schema.yml
│   ├── silver/glb/{rv,bv}/                # Hubs globales, Sat histórico de marcas, as_of_date y PIT
│   ├── silver/sma/{rv,bv}/                # Raw Vault SMA (stg, hubs, links, sats) y Business Satellites
│   ├── gold/sma/                          # 6 dim_*, 4 fct_*, ml_features_sma + tests Star Schema
│   └── dq/                                # Auditorías DQ (reconciliación, market share y continuidad)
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
