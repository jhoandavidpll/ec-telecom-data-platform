"""Pruebas unitarias zero-cloud para DatabricksUploader y DeltaTableRegistrar."""

import io
from unittest.mock import MagicMock, patch

from pipelines.arcotel.databricks_uploader import (
    DatabricksUploader,
    normalize_databricks_host,
    parse_volume_coordinates,
    resolve_catalog_name,
)
from pipelines.arcotel.delta_registrar import DeltaTableRegistrar


def test_normalize_databricks_host():
    assert normalize_databricks_host("dbc-1234.cloud.databricks.com") == "https://dbc-1234.cloud.databricks.com"
    assert normalize_databricks_host("https://dbc-1234.cloud.databricks.com/") == "https://dbc-1234.cloud.databricks.com"
    assert normalize_databricks_host("") == ""


def test_resolve_catalog_name(monkeypatch):
    monkeypatch.delenv("DATABRICKS_CATALOG_DEV", raising=False)
    monkeypatch.delenv("DATABRICKS_CATALOG_PRD", raising=False)
    monkeypatch.setenv("DATABRICKS_CATALOG_PREFIX", "ec_telecom")

    assert resolve_catalog_name("dev") == "ec_telecom_dev"
    assert resolve_catalog_name("prd") == "ec_telecom_prd"
    assert resolve_catalog_name("dev", catalog="custom_cat") == "custom_cat"

    monkeypatch.setenv("DATABRICKS_CATALOG_PRD", "prod_override")
    assert resolve_catalog_name("prd") == "prod_override"


def test_parse_volume_coordinates():
    assert parse_volume_coordinates("/Volumes/ec_telecom_dev/raw_arcotel/landing/sma/file.parquet") == (
        "ec_telecom_dev",
        "raw_arcotel",
        "landing",
    )
    assert parse_volume_coordinates("dbfs:/FileStore/dev/file.parquet") is None


def test_uploader_force_local_overrides_credentials(tmp_path):
    uploader = DatabricksUploader(
        host="dbc-1234.cloud.databricks.com",
        token="dapi_real_token_123",
        env="dev",
        local_fallback_dir=str(tmp_path),
        force_local=True,
    )
    assert uploader.is_cloud_ready is False

    dest = uploader.upload(
        file_buffer=io.BytesIO(b"parquet-bytes"),
        destination_path="/Volumes/{catalog}/raw_arcotel/landing/{domain}/{target_table}/",
        domain="sma",
        target_table="sma_lineas_servicio",
        filename="reporte.parquet",
        partition_path="year=2026/month=12/day=16",
    )
    assert dest.endswith("dev/arcotel/sma/sma_lineas_servicio/year=2026/month=12/day=16/reporte.parquet")
    with open(dest, "rb") as f:
        assert f.read() == b"parquet-bytes"


def test_uploader_volume_files_api_put_and_idempotency():
    uploader = DatabricksUploader(
        host="dbc-1234.cloud.databricks.com",
        token="dapi_real_token_123",
        http_path="",  # evita DDL SQL en esta prueba unitaria
        env="dev",
        catalog="ec_telecom_dev",
    )
    assert uploader.is_cloud_ready is True

    mock_put_resp = MagicMock(status_code=204)
    mock_put_resp.raise_for_status.return_value = None

    with patch("pipelines.arcotel.databricks_uploader.requests.put", return_value=mock_put_resp) as mock_put:
        dest = uploader.upload(
            file_buffer=io.BytesIO(b"PAR1-mock"),
            destination_path="/Volumes/{catalog}/raw_arcotel/landing/{domain}/{target_table}/",
            domain="sma",
            target_table="sma_lineas_servicio",
            filename="1.1.1.parquet",
            partition_path="year=2026/month=12/day=16",
            overwrite=True,
        )

    expected_path = (
        "/Volumes/ec_telecom_dev/raw_arcotel/landing/sma/sma_lineas_servicio/"
        "year=2026/month=12/day=16/1.1.1.parquet"
    )
    assert dest == expected_path
    mock_put.assert_called_once()
    call_args, call_kwargs = mock_put.call_args
    assert call_args[0] == f"https://dbc-1234.cloud.databricks.com/api/2.0/fs/files{expected_path}"
    assert call_kwargs["params"] == {"overwrite": "true"}
    assert call_kwargs["data"] == b"PAR1-mock"

    # Idempotencia: si overwrite=False y HEAD devuelve 200, no ejecuta PUT
    mock_head_resp = MagicMock(status_code=200)
    with (
        patch("pipelines.arcotel.databricks_uploader.requests.head", return_value=mock_head_resp) as mock_head,
        patch("pipelines.arcotel.databricks_uploader.requests.put") as mock_put_skipped,
    ):
        dest2 = uploader.upload(
            file_buffer=io.BytesIO(b"PAR1-mock"),
            destination_path="/Volumes/{catalog}/raw_arcotel/landing/{domain}/{target_table}/",
            domain="sma",
            target_table="sma_lineas_servicio",
            filename="1.1.1.parquet",
            partition_path="year=2026/month=12/day=16",
            overwrite=False,
        )
    assert dest2 == expected_path
    mock_head.assert_called_once()
    mock_put_skipped.assert_not_called()


def test_delta_table_registrar_executes_expected_sql():
    registrar = DeltaTableRegistrar(
        host="dbc-1234.cloud.databricks.com",
        http_path="/sql/1.0/warehouses/abc123",
        token="dapi_real_token_123",
        env="dev",
        catalog="ec_telecom_dev",
    )
    assert registrar.is_ready is True

    mock_cursor = MagicMock()
    mock_cursor.fetchone.return_value = (208,)
    mock_cursor.fetchall.return_value = [
        ("periodo", "string", None),
        ("conecel_telefonia", "string", None),
        ("# Partition Information", "", ""),
    ]

    mock_conn = MagicMock()
    mock_conn.__enter__.return_value = mock_conn
    mock_conn.cursor.return_value.__enter__.return_value = mock_cursor

    with patch("databricks.sql.connect", return_value=mock_conn) as mock_connect:
        results = registrar.register_tables(
            [
                {
                    "table_name": "sma_lineas_servicio",
                    "parquet_path": "/Volumes/ec_telecom_dev/raw_arcotel/landing/sma/sma_lineas_servicio/year=2026/month=12/day=16/test.parquet",
                    "comment": "Test comment",
                }
            ]
        )

    mock_connect.assert_called_once_with(
        server_hostname="dbc-1234.cloud.databricks.com",
        http_path="/sql/1.0/warehouses/abc123",
        access_token="dapi_real_token_123",
    )
    assert len(results) == 1
    assert results[0]["table"] == "ec_telecom_dev.raw_arcotel.sma_lineas_servicio"
    assert results[0]["rows"] == 208
    assert results[0]["cols"] == 2
    executed_sql = [call.args[0] for call in mock_cursor.execute.call_args_list]
    assert any("CREATE CATALOG IF NOT EXISTS `ec_telecom_dev`" in s for s in executed_sql)
    assert any("CREATE SCHEMA IF NOT EXISTS `ec_telecom_dev`.`raw_arcotel`" in s for s in executed_sql)
    assert any("read_files(" in s and "format => 'parquet'" in s for s in executed_sql)
