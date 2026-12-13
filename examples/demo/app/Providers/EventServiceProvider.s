# app/Providers/EventServiceProvider.s - event => listeners (Event::listen)
.include "asmvel.inc"

#             event          listener
listen        "Registered",  LogRegisteredUser      # runs now, in the request
listen        "Registered",  SendEmailVerificationNotification
listen_queued "Registered",  "SendWelcomeEmail"     # implements ShouldQueue
