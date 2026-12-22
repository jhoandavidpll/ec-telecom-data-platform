# Databricks notebook source
# ==============================================================================
# 01 — Registro de Tablas PSA (Delta Lake) para ARCOTEL en Unity Catalog
# ==============================================================================
#
# Propósito:
#   Lee los archivos Parquet más recientes depositados en Unity Catalog Volumes
#   por el pipeline de ingesta de ARCOTEL y los registra/actualiza como tablas
#   Delta Lake gestionadas en `{catalog}.psa_arcotel` (Persistent Staging Area).
#
# Arquitectura 3-niveles Unity Catalog (aislamiento por ambiente en Catálogo):
#   - DEV: `ec_telecom_dev.psa_arcotel.<tabla>`
#   - QAS: `ec_telecom_qas.psa_arcotel.<tabla>`
#   - PRD: `ec_telecom_prd.psa_arcotel.<tabla>`
#
# Tablas registradas:
#   - ec_telecom_{env}.psa_arcotel.sma_lineas_servicio   (Reporte 1.1.1)
#   - ec_telecom_{env}.psa_arcotel.sma_lineas_modalidad  (Reporte 1.1.2)
#   - ec_telecom_{env}.psa_arcotel.sma_lineas_tecnologia (Reporte 1.1.3)
# ==============================================================================

import logging
import os
from pathlib import Path

logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(message)s")
logger = logging.getLogger("register_raw_delta")

# COMMAND ----------
# 1. Obtener ambiente y catálogo de ejecución (Widget interactivo o variable de entorno)
try:
    dbutils.widgets.text("ENV", "dev", "Ambiente (dev, qas, prd)")  # noqa: F821
    dbutils.widgets.text("CATALOG_PREFIX", "ec_telecom", "Prefijo de Catálogo UC")  # noqa: F821
    env = dbutils.widgets.get("ENV").strip().lower()  # noqa: F821
    catalog_prefix = dbutils.widgets.get("CATALOG_PREFIX").strip()  # noqa: F821
except NameError:
    env = os.getenv("ENV", "dev").strip().lower()
    catalog_prefix = os.getenv("DATABRICKS_CATALOG_PREFIX", "ec_telecom").strip()

VALID_ENVS = ("dev", "qas", "prd")
if env not in VALID_ENVS:
    raise ValueError(f"Ambiente no válido: '{env}'. Opciones permitidas: {VALID_ENVS}")

catalog_name = os.getenv(f"DATABRICKS_CATALOG_{env.upper()}", f"{catalog_prefix}_{env}").strip()
schema_name = "psa_arcotel"
volume_name = "files"
full_schema = f"{catalog_name}.{schema_name}"

logger.info("Iniciando registro PSA Delta para ambiente: %s en %s", env.upper(), full_schema)

# COMMAND ----------
# 2. Crear catálogo, esquema y volumen si no existen
try:
    spark.sql(f"CREATE CATALOG IF NOT EXISTS `{catalog_name}` COMMENT 'Catálogo {env.upper()} — EC Telecom Data Platform'")  # noqa: F821
    spark.sql(f"CREATE SCHEMA IF NOT EXISTS `{catalog_name}`.`{schema_name}` COMMENT 'Persistent Staging Area (PSA) cruda de ARCOTEL ({env.upper()})'")  # noqa: F821
    spark.sql(f"CREATE VOLUME IF NOT EXISTS `{catalog_name}`.`{schema_name}`.`{volume_name}` COMMENT 'Volumen PSA inmutable de archivos Parquet'")  # noqa: F821
    logger.info("Estructura Unity Catalog verificada: %s.%s", full_schema, volume_name)
except NameError:
    logger.warning("Sesión 'spark' no detectada. Modo offline/simulación.")


def resolve_latest_parquet_path(base_volume_dir: str) -> str:
    """
    Ubica la partición Hive más reciente (year=YYYY/month=MM/day=DD) dentro del Volume
    para evitar duplicar el acumulado histórico entre ejecuciones de fechas distintas.
    """
    base = Path(base_volume_dir)
    if base.exists():
        parquet_files = sorted(base.rglob("*.parquet"))
        if parquet_files:
            return str(parquet_files[-1])
    return base_volume_dir


# COMMAND ----------
# 3. Definición de fuentes y metadatos de tablas Raw
VOLUME_ROOT = f"/Volumes/{catalog_name}/{schema_name}/{volume_name}/sma"

RAW_TABLES = [
    {
        "table_name": "sma_lineas_servicio",
        "volume_dir": f"{VOLUME_ROOT}/sma_lineas_servicio",
        "comment": "Líneas activas del SMA por servicio y densidad de mercado (ARCOTEL 1.1.1)",
    },
    {
        "table_name": "sma_lineas_modalidad",
        "volume_dir": f"{VOLUME_ROOT}/sma_lineas_modalidad",
        "comment": "Líneas activas del SMA por modalidad pospago/prepago (ARCOTEL 1.1.2)",
    },
    {
        "table_name": "sma_lineas_tecnologia",
        "volume_dir": f"{VOLUME_ROOT}/sma_lineas_tecnologia",
        "comment": "Líneas activas del SMA por tecnología 2G/3G/4G/5G (ARCOTEL 1.1.3)",
    },
]

# COMMAND ----------
# 4. Ingesta / Conversión a Delta Lake
results = []

for item in RAW_TABLES:
    tbl = item["table_name"]
    source_path = resolve_latest_parquet_path(item["volume_dir"])
    full_table_name = f"{full_schema}.{tbl}"

    logger.info("Procesando tabla %s desde %s...", full_table_name, source_path)

    try:
        df = spark.read.parquet(source_path)  # noqa: F821
        row_count = df.count()
        col_count = len(df.columns)

        (
            df.write.format("delta")
            .mode("overwrite")
            .option("overwriteSchema", "true")
            .saveAsTable(full_table_name)
        )

        spark.sql(f"COMMENT ON TABLE {full_table_name} IS '{item['comment']}'")  # noqa: F821

        logger.info(
            "Tabla Delta %s registrada: %d filas, %d columnas.",
            full_table_name,
            row_count,
            col_count,
        )
        results.append(
            {
                "table": full_table_name,
                "status": "SUCCESS",
                "rows": row_count,
                "cols": col_count,
            }
        )

    except NameError:
        results.append(
            {
                "table": full_table_name,
                "status": "OFFLINE_SKIPPED",
                "note": "Runtime Spark no disponible fuera de Databricks",
            }
        )
    except Exception as exc:
        logger.error("Error al registrar %s: %s", full_table_name, exc)
        results.append({"table": full_table_name, "status": "FAILED", "error": str(exc)})

# COMMAND ----------
# 5. Resumen final de ejecución
print("\n" + "=" * 70)
print(f" RESUMEN DE REGISTRO RAW DELTA — CATÁLOGO: {catalog_name} ")
print("=" * 70)
for res in results:
    status = res["status"]
    tbl = res["table"]
    if status == "SUCCESS":
        print(f" [OK] {tbl} -> {res['rows']} filas, {res['cols']} columnas")
    elif status == "OFFLINE_SKIPPED":
        print(f" [INFO] {tbl} -> Simulación offline (sin runtime Spark activo)")
    else:
        print(f" [ERROR] {tbl} -> {res.get('error')}")
print("=" * 70)
