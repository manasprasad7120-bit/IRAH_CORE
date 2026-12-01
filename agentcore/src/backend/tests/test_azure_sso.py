import unittest

from agentcore.azure_sso import (
    AZURE_CONSUMER_TENANT_ID,
    get_allowed_azure_issuer,
)


ORGANIZATION_TENANT_ID = "46bca45a-a620-4d48-af3d-f65ead1e29df"


class AllowedAzureIssuerTests(unittest.TestCase):
    def test_accepts_configured_organization_issuer(self):
        claims = {
            "tid": ORGANIZATION_TENANT_ID,
            "iss": f"https://login.microsoftonline.com/{ORGANIZATION_TENANT_ID}/v2.0",
        }

        self.assertEqual(
            get_allowed_azure_issuer(claims, ORGANIZATION_TENANT_ID),
            claims["iss"],
        )

    def test_accepts_personal_microsoft_account_issuer(self):
        claims = {
            "tid": AZURE_CONSUMER_TENANT_ID,
            "iss": f"https://login.microsoftonline.com/{AZURE_CONSUMER_TENANT_ID}/v2.0",
        }

        self.assertEqual(
            get_allowed_azure_issuer(claims, ORGANIZATION_TENANT_ID),
            claims["iss"],
        )

    def test_rejects_another_organization(self):
        tenant_id = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
        claims = {
            "tid": tenant_id,
            "iss": f"https://login.microsoftonline.com/{tenant_id}/v2.0",
        }

        self.assertIsNone(get_allowed_azure_issuer(claims, ORGANIZATION_TENANT_ID))

    def test_rejects_issuer_mismatch(self):
        claims = {
            "tid": ORGANIZATION_TENANT_ID,
            "iss": "https://login.microsoftonline.com/evil/v2.0",
        }

        self.assertIsNone(get_allowed_azure_issuer(claims, ORGANIZATION_TENANT_ID))

    def test_rejects_missing_tenant_or_issuer(self):
        self.assertIsNone(
            get_allowed_azure_issuer(
                {"iss": "https://login.microsoftonline.com/x/v2.0"},
                ORGANIZATION_TENANT_ID,
            )
        )
        self.assertIsNone(
            get_allowed_azure_issuer({"tid": ORGANIZATION_TENANT_ID}, ORGANIZATION_TENANT_ID)
        )


if __name__ == "__main__":
    unittest.main()
