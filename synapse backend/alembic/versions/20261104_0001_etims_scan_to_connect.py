"""separate eTIMS OSCU/VSCU configuration and add buyer PIN

Revision ID: 20261104_0001
Revises:
Create Date: 2026-11-04
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "20261104_0001"
down_revision: Union[str, None] = None
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def _add_column_if_missing(table_name: str, column: sa.Column) -> None:
    """Keep the revision safe for databases bootstrapped by create_all()."""
    bind = op.get_bind()
    inspector = sa.inspect(bind)
    if table_name not in inspector.get_table_names():
        return
    existing = {item["name"] for item in inspector.get_columns(table_name)}
    if column.name not in existing:
        op.add_column(table_name, column)


def upgrade() -> None:
    _add_column_if_missing(
        "etims_configurations",
        sa.Column(
            "integration_method",
            sa.String(length=16),
            nullable=False,
            server_default="OSCU",
        ),
    )
    _add_column_if_missing(
        "etims_configurations",
        sa.Column(
            "connection_state",
            sa.String(length=32),
            nullable=False,
            server_default="INCOMPLETE",
        ),
    )
    _add_column_if_missing(
        "etims_configurations",
        sa.Column("taxpayer_name", sa.String(length=160), nullable=True),
    )
    _add_column_if_missing(
        "etims_configurations",
        sa.Column("branch_name", sa.String(length=120), nullable=True),
    )
    _add_column_if_missing(
        "etims_configurations",
        sa.Column("device_id", sa.String(length=64), nullable=True),
    )
    _add_column_if_missing(
        "etims_configurations",
        sa.Column("sdc_id", sa.String(length=64), nullable=True),
    )
    _add_column_if_missing(
        "etims_configurations",
        sa.Column("mrc_no", sa.String(length=64), nullable=True),
    )
    _add_column_if_missing(
        "etims_configurations",
        sa.Column("cmc_key_encrypted", sa.Text(), nullable=True),
    )
    _add_column_if_missing(
        "etims_configurations",
        sa.Column("sign_key_encrypted", sa.Text(), nullable=True),
    )
    _add_column_if_missing(
        "etims_configurations",
        sa.Column("intrl_key_encrypted", sa.Text(), nullable=True),
    )
    _add_column_if_missing(
        "etims_configurations",
        sa.Column("last_verified_at", sa.TIMESTAMP(), nullable=True),
    )
    _add_column_if_missing(
        "invoices",
        sa.Column("client_kra_pin", sa.String(length=11), nullable=True),
    )
    _add_column_if_missing(
        "invoice_items",
        sa.Column("kra_item_code", sa.String(length=64), nullable=True),
    )
    _add_column_if_missing(
        "invoice_items",
        sa.Column("kra_item_class_code", sa.String(length=32), nullable=True),
    )
    _add_column_if_missing(
        "invoice_items",
        sa.Column("kra_unit_code", sa.String(length=8), nullable=True),
    )
    _add_column_if_missing(
        "etims_submissions",
        sa.Column("internal_data", sa.Text(), nullable=True),
    )


def downgrade() -> None:
    op.drop_column("etims_submissions", "internal_data")
    op.drop_column("invoice_items", "kra_unit_code")
    op.drop_column("invoice_items", "kra_item_class_code")
    op.drop_column("invoice_items", "kra_item_code")
    op.drop_column("invoices", "client_kra_pin")
    op.drop_column("etims_configurations", "last_verified_at")
    op.drop_column("etims_configurations", "intrl_key_encrypted")
    op.drop_column("etims_configurations", "sign_key_encrypted")
    op.drop_column("etims_configurations", "cmc_key_encrypted")
    op.drop_column("etims_configurations", "mrc_no")
    op.drop_column("etims_configurations", "sdc_id")
    op.drop_column("etims_configurations", "device_id")
    op.drop_column("etims_configurations", "branch_name")
    op.drop_column("etims_configurations", "taxpayer_name")
    op.drop_column("etims_configurations", "connection_state")
    op.drop_column("etims_configurations", "integration_method")
