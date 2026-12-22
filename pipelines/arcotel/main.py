"""
Orquestador Principal del Pipeline de Ingesta ARCOTEL.
Lee la configuración metadata-driven (config/sources.yml), descubre los archivos Excel en la web,
los estandariza a formato Parquet, los carga a Unity Catalog Volumes (o almacenamiento local)
y opcionalmente registra las tablas Delta crudas en `{catalog}.psa_arcotel` (PSA).
"""

import argparse
import logging
import os
import sys
import time
from datetime import datetime
from pathlib import Path
from typing import Any, Dict, List, Optional

import yaml
from dotenv import load_dotenv

from pipelines.arcotel.databricks_uploader import DatabricksUploader
from pipelines.arcotel.delta_registrar import DeltaTableRegistrar
from pipelines.arcotel.parser import ExcelParser
from pipelines.arcotel.scraper import ArcotelScraper

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
    handlers=[logging.StreamHandler(sys.stdout)],
)
logger = logging.getLogger("pipelines.arcotel.main")

DEFAULT_VOLUME_PATH_TEMPLATE = "/Volumes/{catalog}/psa_arcotel/files/{domain}/{target_table}/"


def get_execution_partition_path(execution_time: Optional[datetime] = None) -> str:
    """
    Genera la ruta de particionamiento jerárquico Hive (year=YYYY/month=MM/day=DD)
    basado en la fecha exacta de ejecución/ingesta.
    Garantiza reproducibilidad, auditoría e independencia del nombrado de archivos de origen.
    """
    ts = execution_time or datetime.now()
    return f"year={ts.year}/month={ts.month:02d}/day={ts.day:02d}"


def load_config(config_path: str = "config/sources.yml") -> Dict[str, Any]:
    """Carga y valida el archivo de configuración YAML de fuentes."""
    path = Path(config_path)
    if not path.exists():
        raise FileNotFoundError(f"Archivo de configuración no encontrado: {config_path}")

    with open(path, "r", encoding="utf-8") as f:
        data = yaml.safe_load(f)

    if not data or "sources" not in data:
        raise ValueError(f"Estructura inválida en {config_path}: debe contener una clave 'sources'")

    return data


def run_pipeline(
    env: str = "dev",
    source_id_filter: Optional[str] = None,
    config_path: str = "config/sources.yml",
    force_local: bool = False,
    dry_run: bool = False,
    latest_only: bool = True,
    register_delta: bool = True,
) -> int:
    """Ejecuta el ciclo de vida completo de ingesta para las fuentes configuradas. Retorna # de errores."""
    start_time = time.time()
    load_dotenv()  # Cargar variables de entorno desde .env si existe

    logger.info("=" * 70)
    logger.info("INICIANDO PIPELINE DE INGESTA ARCOTEL — AMBIENTE: %s", env.upper())
    logger.info("=" * 70)

    config = load_config(config_path)
    sources: List[Dict[str, Any]] = config["sources"]

    if source_id_filter:
        sources = [s for s in sources if s.get("id") == source_id_filter]
        if not sources:
            logger.error("No se encontró la fuente con id: '%s'", source_id_filter)
            return 1

    scraper = ArcotelScraper()
    parser = ExcelParser()
    uploader = DatabricksUploader(
        env=env,
        local_fallback_dir="data/bronze",
        force_local=force_local,
    )

    total_processed = 0
    total_errors = 0
    delta_specs: List[Dict[str, str]] = []

    for src in sources:
        src_id = src["id"]
        src_domain = src["domain"]
        target_table = src.get("target_table", f"{src_domain}_{src_id}")
        portal_url = src["portal_url"]
        link_pattern = src.get("link_pattern")
        sheet_pattern = src.get("sheet_pattern")
        header_keywords = src.get("header_keywords", [])
        volume_path_template = src.get(
            "volume_path_template",
            src.get("dbfs_path_template", DEFAULT_VOLUME_PATH_TEMPLATE),
        )

        logger.info("-" * 60)
        logger.info("Procesando Fuente: [%s] — %s", src_id, src.get("title", ""))
        logger.info("URL Objetivo: %s", portal_url)

        try:
            # 1. Scraping del DOM
            html = scraper.fetch_html(portal_url)
            links = scraper.extract_download_links(html, base_url=portal_url, link_pattern=link_pattern)

            if not links:
                logger.warning("No se encontraron enlaces que coincidan para %s", src_id)
                continue

            logger.info("Descargas candidatas encontradas: %d", len(links))

            # Optimización arquitectónica: el archivo más reciente ya contiene todo el acumulado histórico
            if latest_only and len(links) > 1:
                latest_link = scraper.select_latest_link(links)
                logger.info(
                    "Modo 'latest-only' activo: procesando únicamente el corte más reciente (%s) "
                    "que contiene el acumulado total. (Usa --all-history si deseas descargar todos los %d archivos).",
                    latest_link["filename"],
                    len(links),
                )
                links = [latest_link]

            latest_landed_path: Optional[str] = None

            # 2. Descargar y procesar cada archivo encontrado
            for item in links:
                file_url = item["url"]
                original_filename = item["filename"]
                parquet_filename = Path(original_filename).stem + ".parquet"

                logger.info("Descargando: %s (%s)", original_filename, file_url)
                excel_buffer = scraper.download_file(file_url)

                if dry_run:
                    logger.info("[DRY-RUN] Simulación completa para %s. No se guardará.", parquet_filename)
                    continue

                # 3. Parsear Excel en memoria y convertir a Parquet
                logger.info("Parseando y normalizando Excel en memoria...")
                df = parser.parse_excel_to_dataframe(
                    excel_data=excel_buffer,
                    source_id=src_id,
                    source_filename=original_filename,
                    sheet_pattern=sheet_pattern,
                    header_keywords=header_keywords,
                )

                parquet_buffer = parser.dataframe_to_parquet_buffer(df)

                # 4. Cargar a Unity Catalog Volume o almacenamiento local con Hive Partitioning
                partition_path = get_execution_partition_path()

                dest_path = uploader.upload(
                    file_buffer=parquet_buffer,
                    destination_path=volume_path_template,
                    domain=src_domain,
                    target_table=target_table,
                    filename=parquet_filename,
                    partition_path=partition_path,
                    overwrite=True,
                )

                logger.info("Destino final aterrizado: %s", dest_path)
                latest_landed_path = dest_path
                total_processed += 1

            if latest_landed_path and uploader.is_cloud_ready:
                delta_specs.append(
                    {
                        "table_name": target_table,
                        "parquet_path": latest_landed_path,
                        "comment": f"{src.get('title', target_table)} (ARCOTEL {src.get('code', '')})".strip(),
                    }
                )

        except Exception as e:
            logger.error("Error procesando fuente %s: %s", src_id, e, exc_info=True)
            total_errors += 1

    # 5. Registro automático de tablas Delta en {catalog}.raw_arcotel
    if register_delta and delta_specs and not dry_run and uploader.is_cloud_ready:
        registrar = DeltaTableRegistrar(env=env, catalog=uploader.catalog)
        if registrar.is_ready:
            logger.info("-" * 60)
            logger.info(
                "Registrando %d tablas Delta en %s.%s...",
                len(delta_specs),
                registrar.catalog,
                registrar.psa_schema,
            )
            try:
                registrar.register_tables(delta_specs)
            except Exception as e:
                logger.error("Error registrando tablas Delta en Databricks: %s", e, exc_info=True)
                total_errors += 1
        else:
            logger.warning(
                "DATABRICKS_HTTP_PATH no configurado; se omite el registro automático de tablas Delta."
            )

    elapsed = time.time() - start_time
    logger.info("=" * 70)
    logger.info(
        "RESUMEN DE INGESTA: %d archivos procesados con éxito | %d errores | Tiempo total: %.2fs",
        total_processed,
        total_errors,
        elapsed,
    )
    logger.info("=" * 70)
    return total_errors


def main():
    parser = argparse.ArgumentParser(
        description="Pipeline de Ingesta ARCOTEL a Databricks Unity Catalog Volumes y Delta Lake"
    )
    parser.add_argument(
        "--env",
        default=os.getenv("ENV", "dev"),
        choices=["dev", "qas", "prd"],
        help="Ambiente de ejecución (dev | qas | prd)",
    )
    parser.add_argument(
        "--source",
        dest="source_id",
        default=None,
        help="Filtrar por ID específico de fuente en config/sources.yml",
    )
    parser.add_argument(
        "--config",
        default="config/sources.yml",
        help="Ruta al catálogo de configuración YAML",
    )
    parser.add_argument(
        "--local",
        action="store_true",
        help="Forzar almacenamiento local en ./data/bronze sin conectar a Databricks",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Ejecutar descubrimiento y descarga sin escribir destino final",
    )
    parser.add_argument(
        "--all-history",
        action="store_true",
        help="Descargar todos los archivos históricos del portal en lugar de solo el más reciente acumulado",
    )
    parser.add_argument(
        "--skip-delta-register",
        action="store_true",
        help="Subir los Parquet al Volume sin registrar/actualizar las tablas Delta en psa_arcotel",
    )

    args = parser.parse_args()
    errors = run_pipeline(
        env=args.env,
        source_id_filter=args.source_id,
        config_path=args.config,
        force_local=args.local,
        dry_run=args.dry_run,
        latest_only=not args.all_history,
        register_delta=not args.skip_delta_register,
    )
    if errors > 0:
        sys.exit(1)


if __name__ == "__main__":
    main()
