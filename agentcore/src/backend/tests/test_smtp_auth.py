import unittest
from email.message import EmailMessage
from types import SimpleNamespace
from unittest.mock import patch

from agentcore.services.notifications.user_email import (
    SmtpConfig,
    _load_smtp_config,
    _send_message_sync,
)


class SmtpAuthenticationTests(unittest.TestCase):
    def test_smtp_config_requires_credentials(self):
        settings = SimpleNamespace(
            smtp_host="smtp.example.com",
            smtp_port=587,
            smtp_from_email="noreply@example.com",
            smtp_username="mailer",
            smtp_password=" ",
            smtp_use_tls=True,
        )

        with self.assertRaisesRegex(ValueError, "SMTP_USERNAME and SMTP_PASSWORD"):
            _load_smtp_config(settings)

    def test_smtp_config_rejects_plaintext_authentication(self):
        settings = SimpleNamespace(
            smtp_host="smtp.example.com",
            smtp_port=587,
            smtp_from_email="noreply@example.com",
            smtp_username="mailer",
            smtp_password="secret",
            smtp_use_tls=False,
            smtp_use_ssl=False,
        )

        with self.assertRaisesRegex(ValueError, "requires TLS"):
            _load_smtp_config(settings)

    def test_starttls_connection_authenticates_before_sending(self):
        smtp_config = SmtpConfig(
            host="smtp.example.com",
            port=587,
            from_email="noreply@example.com",
            from_name=None,
            username="mailer",
            password="secret",
            use_tls=True,
            use_ssl=False,
            timeout_seconds=7,
        )
        message = EmailMessage()

        with patch(
            "agentcore.services.notifications.user_email.smtplib.SMTP"
        ) as smtp:
            server = smtp.return_value.__enter__.return_value
            _send_message_sync(smtp_config=smtp_config, message=message)

        server.starttls.assert_called_once()
        server.login.assert_called_once_with("mailer", "secret")
        server.send_message.assert_called_once_with(message)

    def test_ssl_connection_authenticates_before_sending(self):
        smtp_config = SmtpConfig(
            host="smtp.example.com",
            port=465,
            from_email="noreply@example.com",
            from_name=None,
            username="mailer",
            password="secret",
            use_tls=False,
            use_ssl=True,
            timeout_seconds=7,
        )
        message = EmailMessage()

        with patch(
            "agentcore.services.notifications.user_email.smtplib.SMTP_SSL"
        ) as smtp:
            server = smtp.return_value.__enter__.return_value
            _send_message_sync(smtp_config=smtp_config, message=message)

        server.login.assert_called_once_with("mailer", "secret")
        server.send_message.assert_called_once_with(message)


if __name__ == "__main__":
    unittest.main()
