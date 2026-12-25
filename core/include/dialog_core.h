// The Dialog core for the Apple Watch app (watch/core/src/lib.rs).
#ifndef DIALOG_CORE_H
#define DIALOG_CORE_H

#include <stdbool.h>
#include <stdint.h>

// Strings given to a callback are valid only during the call. Callbacks run on the core's
// threads.
typedef void (*dialog_event_cb)(const char *event_json);
typedef void (*dialog_reply_cb)(void *ctx, bool ok, const char *text);

// 0 on success, 1 for an invalid argument, 2 when the core cannot start.
int32_t dialog_start(const char *data_dir, const char *default_server_url, dialog_event_cb on_event);

// `done` is called exactly once: the JSON result when ok, otherwise "<code>: <message>".
void dialog_invoke(const char *cmd, const char *req_json, void *ctx, dialog_reply_cb done);

// The QR code of `content`: one line per row, '1' dark and '0' light, no quiet zone. Null when
// the text does not fit. Free the result with dialog_string_free.
char *dialog_qr(const char *content);
void dialog_string_free(char *s);

#endif
