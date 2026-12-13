# `asmvel/mail`

Native MIME email builder (RFC 5322 + quoted-printable HTML) with `log`, plain `smtp`, `smtps` (implicit TLS 1.3), and `starttls` transports plus `AUTH PLAIN` and CRLF header-injection protection.

## Install

```bash
anvil package:add mail
```

## Configuration

```env
MAIL_MAILER=log          # log | smtp | smtps | starttls
MAIL_HOST=127.0.0.1
MAIL_PORT=587
MAIL_USERNAME=
MAIL_PASSWORD=
MAIL_FROM_ADDRESS=hello@example.com
MAIL_FROM_NAME=Asmvel
```
