from collections.abc import Mapping
from typing import Any


AZURE_CONSUMER_TENANT_ID = "9188040d-6c67-4c5b-b112-36a304b66dad"


def get_allowed_azure_issuer(
    claims: Mapping[str, Any],
    organization_tenant_id: str,
) -> str | None:
    tenant_id = claims.get("tid")
    issuer = claims.get("iss")
    if not isinstance(tenant_id, str) or not isinstance(issuer, str):
        return None

    allowed_tenant_ids = {
        organization_tenant_id.strip().casefold(),
        AZURE_CONSUMER_TENANT_ID,
    }
    if tenant_id.casefold() not in allowed_tenant_ids:
        return None

    expected_issuer = f"https://login.microsoftonline.com/{tenant_id}/v2.0"
    return issuer if issuer == expected_issuer else None
