"""
Módulo de Carga a Databricks Unity Catalog Volumes y Almacenamiento Local (Idempotente).
Permite subir archivos Parquet a Unity Catalog Volumes (/Volumes/{catalog}/psa_arcotel/files/...)
mediante la Files API REST (/api/2.0/fs/files), o a un directorio local en desarrollo,
garantizando idempotencia y soporte para particionamiento jerárquico Hive.
"""

import io
import logging
import os
from pathlib import Path
from typing import Optional, Set, Tuple, Union

import requests

logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(message)s")
logger = logging.getLogger(__name__)


def normalize_databricks_host(raw_host: str) -> str:
    """Normaliza DATABRICKS_HOST asegurando esquema https:// y sin barra final."""
    cleaned = (raw_host or "").strip().rstrip("/")
    if not cleaned:
        return ""
    if not cleaned.startswith(("http://", "https://")):
        cleaned = f"https://{cleaned}"
    return cleaned


def resolve_catalog_name(env: str, catalog: Optional[str] = None) -> str:
    """Resuelve el catálogo Unity Catalog para el ambiente dado (ej. ec_telecom_dev)."""
    if catalog:
        return catalog.strip()
    env_clean = (env or "dev").strip().lower()
    env_override = os.getenv(f"DATABRICKS_CATALOG_{env_clean.upper()}", "").strip()
    if env_override:
        return env_override
    prefix = os.getenv("DATABRICKS_CATALOG_PREFIX", "ec_telecom").strip()
    return f"{prefix}_{env_clean}"


def parse_volume_coordinates(volume_path: str) -> Optional[Tuple[str, str, str]]:
    """Extrae (catalog, schema, volume) desde una ruta '/Volumes/<catalog>/<schema>/<volume>/...'."""
    parts = [p for p in volume_path.strip().split("/") if p]
    if len(parts) >= 4 and parts[0].lower() == "volumes":
        return parts[1], parts[2], parts[3]
    return None


class DatabricksUploader:
    """Cliente para la subida de datos a Unity Catalog Volumes (Files API) o almacenamiento local."""

    def __init__(
        self,
        host: Optional[str] = None,
        token: Optional[str] = None,
        http_path: Optional[str] = None,
        env: str = "dev",
        catalog: Optional[str] = None,
        local_fallback_dir: str = "data/bronze",
        force_local: bool = False,
    ):
        self.host = normalize_databricks_host(host if host is not None else os.getenv("DATABRICKS_HOST", ""))
        self.token = (token if token is not None else os.getenv("DATABRICKS_TOKEN", "")).strip()
        self.http_path = (http_path if http_path is not None else os.getenv("DATABRICKS_HTTP_PATH", "")).strip()
        self.env = (env or os.getenv("ENV", "dev")).strip().lower()
        self.catalog = resolve_catalog_name(self.env, catalog=catalog)
        self.local_fallback_dir = local_fallback_dir or "data/bronze"
        self.force_local = force_local
        self._ensured_volumes: Set[Tuple[str, str, str]] = set()

        has_valid_creds = bool(
            self.host and self.token and not self.token.startswith("dapi_tu_token")
        )
        self.is_cloud_ready = has_valid_creds and not self.force_local

        if self.is_cloud_ready:
            logger.info(
                "Databricks Unity Catalog configurado hacia: %s (Ambiente: %s | Catálogo: %s)",
                self.host,
                self.env,
                self.catalog,
            )
        elif self.force_local:
            logger.info(
                "Modo local forzado (--local). Se usará almacenamiento local en: %s",
                self.local_fallback_dir,
            )
        else:
            logger.info(
                "Databricks no configurado o credenciales de ejemplo. Se usará almacenamiento local en: %s",
                self.local_fallback_dir,
            )

    def _auth_headers(self) -> dict:
        return {"Authorization": f"Bearer {self.token}"}

    def ensure_volume_exists(self, catalog: str, schema: str, volume: str) -> None:
        """
        Asegura que el catálogo, esquema y volumen Unity Catalog existan usando databricks-sql-connector.
        Cachea las coordenadas ya verificadas en memoria para evitar DDL repetidos por archivo.
        """
        coords = (catalog, schema, volume)
        if not self.is_cloud_ready or coords in self._ensured_volumes:
            return
        if not self.http_path:
            logger.warning(
                "DATABRICKS_HTTP_PATH no configurado; se omitirá la creación automática del volumen %s.%s.%s.",
                catalog,
                schema,
                volume,
            )
            return

        from databricks import sql as databricks_sql

        server_hostname = self.host.replace("https://", "").replace("http://", "")
        with databricks_sql.connect(
            server_hostname=server_hostname,
            http_path=self.http_path,
            access_token=self.token,
        ) as conn:
            with conn.cursor() as cur:
                cur.execute(
                    f"CREATE CATALOG IF NOT EXISTS `{catalog}` "
                    f"COMMENT 'Catálogo {self.env.upper()} — EC Telecom Data Platform'"
                )
                cur.execute(
                    f"CREATE SCHEMA IF NOT EXISTS `{catalog}`.`{schema}` "
                    f"COMMENT 'Persistent Staging Area (PSA) cruda ({self.env.upper()})'"
                )
                cur.execute(
                    f"CREATE VOLUME IF NOT EXISTS `{catalog}`.`{schema}`.`{volume}` "
                    f"COMMENT 'Volumen PSA inmutable de archivos Parquet ingeridos'"
                )

        self._ensured_volumes.add(coords)
        logger.info("Volumen Unity Catalog verificado/creado: %s.%s.%s", catalog, schema, volume)

    def file_exists_in_volume(self, volume_path: str) -> bool:
        """Verifica si un archivo ya existe en Unity Catalog Volume vía Files API (HEAD)."""
        if not self.is_cloud_ready:
            return False

        clean_path = "/" + volume_path.lstrip("/")
        url = f"{self.host}/api/2.0/fs/files{clean_path}"

        try:
            response = requests.head(url, headers=self._auth_headers(), timeout=15)
            return response.status_code == 200
        except requests.RequestException:
            return False

    def upload_to_volume(
        self,
        file_buffer: Union[io.BytesIO, bytes],
        destination_volume_path: str,
        overwrite: bool = True,
    ) -> bool:
        """
        Sube un buffer binario a Unity Catalog Volumes mediante la Files API REST de Databricks.
        Soporta archivos de hasta 5 GB en una sola petición PUT binaria (sin codificación base64).
        """
        raw_bytes = file_buffer.getvalue() if isinstance(file_buffer, io.BytesIO) else file_buffer
        clean_path = "/" + destination_volume_path.lstrip("/")
        url = f"{self.host}/api/2.0/fs/files{clean_path}"
        params = {"overwrite": "true" if overwrite else "false"}

        response = requests.put(
            url,
            headers=self._auth_headers(),
            params=params,
            data=raw_bytes,
            timeout=60,
        )
        response.raise_for_status()
        logger.info(
            "Archivo subido exitosamente a Unity Catalog Volume (%d bytes): %s",
            len(raw_bytes),
            clean_path,
        )
        return True

    def upload_to_local(
        self, file_buffer: Union[io.BytesIO, bytes], relative_path: str
    ) -> str:
        """Guarda el archivo en el sistema de archivos local para desarrollo y pruebas."""
        raw_bytes = file_buffer.getvalue() if isinstance(file_buffer, io.BytesIO) else file_buffer
        target_path = Path(self.local_fallback_dir) / self.env / relative_path.lstrip("/")
        target_path.parent.mkdir(parents=True, exist_ok=True)

        with open(target_path, "wb") as f:
            f.write(raw_bytes)

        logger.info("Archivo guardado localmente: %s", target_path)
        return str(target_path)

    def upload(
        self,
        file_buffer: Union[io.BytesIO, bytes],
        destination_path: str,
        domain: str,
        target_table: str,
        filename: str,
        partition_path: Optional[str] = None,
        overwrite: bool = True,
    ) -> str:
        """
        Punto de entrada unificado: sube a Unity Catalog Volumes si las credenciales están presentes,
        o a almacenamiento local con soporte para particionamiento estilo Hive (year=YYYY/month=MM/day=DD).
        """
        formatted_dest = destination_path.format(
            catalog=self.catalog,
            env=self.env,
            domain=domain,
            target_table=target_table,
        ).rstrip("/")

        if partition_path:
            final_volume_path = f"{formatted_dest}/{partition_path}/{filename}"
            relative_local = f"arcotel/{domain}/{target_table}/{partition_path}/{filename}"
        else:
            final_volume_path = f"{formatted_dest}/{filename}"
            relative_local = f"arcotel/{domain}/{target_table}/{filename}"

        if self.is_cloud_ready:
            coords = parse_volume_coordinates(final_volume_path)
            if coords:
                self.ensure_volume_exists(*coords)

            if not overwrite and self.file_exists_in_volume(final_volume_path):
                logger.info(
                    "El archivo ya existe en Unity Catalog Volume. Omitiendo por idempotencia: %s",
                    final_volume_path,
                )
                return final_volume_path

            self.upload_to_volume(file_buffer, final_volume_path, overwrite=overwrite)
            return final_volume_path

        return self.upload_to_local(file_buffer, relative_local)
