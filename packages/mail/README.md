# `asmvel/mail`

Send HTML and plain-text emails from templates using **SMTP** (with TLS / STARTTLS authentication) or log emails locally during development.

## Install

```bash
anvil package:add mail
```

## Quick Start: Send an Email From a Template

1. Create a template in `resources/views/emails/welcome.av.html`:

```html
<h1>Welcome, {{ $name }}!</h1>
<p>Thanks for joining our app.</p>
```

2. Send it from a controller or background job:

```asm
.include "asmvel.inc"

action_fn send_welcome_mail
    view_var "name", "Alice"
    strlit rdi, rsi, "alice@example.com"
    cstr rdx, "Welcome to MyApp"
    cstr rcx, "emails.welcome"
    call av_mail_view
end_fn
```

## Configuration (`.env`)

```env
# Development: prints emails to storage/logs/mail.log
MAIL_MAILER=log

# Production SMTP with TLS / STARTTLS:
# MAIL_MAILER=smtp
# MAIL_HOST=smtp.mailgun.org
# MAIL_PORT=587
# MAIL_ENCRYPTION=starttls
# MAIL_USERNAME=postmaster@example.com
# MAIL_PASSWORD=secret
# MAIL_FROM_ADDRESS=hello@example.com
```
