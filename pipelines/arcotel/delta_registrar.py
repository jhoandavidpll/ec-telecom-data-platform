"""
Registro de Tablas Delta en Capa PSA (Persistent Staging Area — Unity Catalog) desde Volumes.
Ejecuta SQL sobre Databricks SQL Warehouse usando databricks-sql-connector (mismo driver que dbt-databricks),
permitiendo registrar las tablas crudas tanto desde CLI local como desde GitHub Actions sin notebook manual.
"""

import logging
import os
from typing import Dict, List, Optional

from pipelines.arcotel.databricks_uploader import normalize_databricks_host, resolve_catalog_name

logger = logging.getLogger(__name__)


class DeltaTableRegistrar:
    """Registra archivos Parquet de Unity Catalog Volumes como tablas Delta gestionadas."""

    def __init__(
        self,
        host: Optional[str] = None,
        http_path: Optional[str] = None,
        token: Optional[str] = None,
        env: str = "dev",
        catalog: Optional[str] = None,
        psa_schema: str = "psa_arcotel",
    ):
        self.host = normalize_databricks_host(host if host is not None else os.getenv("DATABRICKS_HOST", ""))
        self.server_hostname = self.host.replace("https://", "").replace("http://", "")
        self.http_path = (http_path if http_path is not None else os.getenv("DATABRICKS_HTTP_PATH", "")).strip()
        self.token = (token if token is not None else os.getenv("DATABRICKS_TOKEN", "")).strip()
        self.env = (env or os.getenv("ENV", "dev")).strip().lower()
        self.catalog = resolve_catalog_name(self.env, catalog=catalog)
        self.psa_schema = psa_schema

        self.is_ready = bool(
            self.server_hostname
            and self.http_path
            and self.token
            and not self.token.startswith("dapi_tu_token")
        )

    @staticmethod
    def _escape_sql_literal(value: str) -> str:
        return value.replace("'", "''")

    def register_tables(self, table_specs: List[Dict[str, str]]) -> List[Dict[str, object]]:
        """
        Registra o reemplaza una lista de tablas Delta en `{catalog}.{raw_schema}.{table_name}`.

        Cada elemento de `table_specs` debe contener:
          - `table_name`: nombre de la tabla destino (ej. 'sma_lineas_servicio')
          - `parquet_path`: ruta absoluta en Unity Catalog Volume (archivo o carpeta particionada)
          - `comment`: descripción opcional de la tabla
        """
        if not self.is_ready:
            raise RuntimeError(
                "Credenciales SQL de Databricks incompletas (se requieren DATABRICKS_HOST, "
                "DATABRICKS_HTTP_PATH y DATABRICKS_TOKEN)."
            )

        from databricks import sql as databricks_sql

        results: List[Dict[str, object]] = []
        with databricks_sql.connect(
            server_hostname=self.server_hostname,
            http_path=self.http_path,
            access_token=self.token,
        ) as conn:
            with conn.cursor() as cur:
                cur.execute(
                    f"CREATE CATALOG IF NOT EXISTS `{self.catalog}` "
                    f"COMMENT 'Catálogo {self.env.upper()} — EC Telecom Data Platform'"
                )
                cur.execute(
                    f"CREATE SCHEMA IF NOT EXISTS `{self.catalog}`.`{self.psa_schema}` "
                    f"COMMENT 'Persistent Staging Area (PSA) cruda de ARCOTEL ({self.env.upper()})'"
                )

                for spec in table_specs:
                    table_name = spec["table_name"]
                    parquet_path = spec["parquet_path"]
                    comment = spec.get("comment", "")
                    full_table = f"`{self.catalog}`.`{self.psa_schema}`.`{table_name}`"
                    safe_path = self._escape_sql_literal(parquet_path)

                    logger.info("Registrando tabla Delta %s desde %s...", full_table, parquet_path)

                    # read_files con format => 'parquet' infiere el esquema Parquet directamente;
                    # excluimos _rescued_data para mantener exactamente las columnas del Parquet.
                    cur.execute(
                        f"CREATE OR REPLACE TABLE {full_table} AS "
                        f"SELECT * EXCEPT (_rescued_data) "
                        f"FROM read_files('{safe_path}', format => 'parquet')"
                    )

                    if comment:
                        safe_comment = self._escape_sql_literal(comment)
                        cur.execute(f"COMMENT ON TABLE {full_table} IS '{safe_comment}'")

                    cur.execute(f"SELECT COUNT(*) FROM {full_table}")
                    row_count = cur.fetchone()[0]

                    cur.execute(f"DESCRIBE TABLE {full_table}")
                    col_rows = [
                        r for r in cur.fetchall()
                        if r[0] and not str(r[0]).startswith("#")
                    ]
                    col_count = len(col_rows)

                    logger.info(
                        "Tabla Delta %s.%s.%s registrada: %d filas, %d columnas.",
                        self.catalog,
                        self.psa_schema,
                        table_name,
                        row_count,
                        col_count,
                    )
                    results.append(
                        {
                            "table": f"{self.catalog}.{self.psa_schema}.{table_name}",
                            "status": "SUCCESS",
                            "rows": row_count,
                            "cols": col_count,
                            "source_path": parquet_path,
                        }
                    )

        return results
