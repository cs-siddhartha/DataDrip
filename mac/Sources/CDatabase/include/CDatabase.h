#pragma once
#include <sqlite3.h>

// libpq is loaded at runtime so the SQLite app also works without PostgreSQL installed.
int dd_load_postgres(const char *path);
int dd_load_default_postgres(void);

// These values are defined by libpq's stable ABI; Swift callers use names instead of interpreting driver integers.
enum {
    DD_CONNECTION_OK = 0,
    DD_RESULT_EMPTY_QUERY = 0,
    DD_RESULT_COMMAND_OK = 1,
    DD_RESULT_TUPLES_OK = 2,
    DD_RESULT_COPY_OUT = 3,
    DD_RESULT_COPY_IN = 4,
    DD_RESULT_COPY_BOTH = 8,
    DD_RESULT_SINGLE_TUPLE = 9,
    DD_TRANSACTION_INTRANS = 2,
    DD_TRANSACTION_INERROR = 3
};
void *dd_connect(const char *info);
int dd_status(void *connection);
const char *dd_error(void *connection);
void dd_finish(void *connection);
int dd_send(void *connection, const char *sql);
int dd_single_rows(void *connection);
void *dd_result(void *connection);
int dd_result_status(void *result);
int dd_columns(void *result);
int dd_rows(void *result);
const char *dd_column(void *result, int column);
int dd_is_null(void *result, int row, int column);
const char *dd_value(void *result, int row, int column);
const char *dd_result_error(void *result);
const char *dd_command(void *result);
void dd_clear(void *result);
void *dd_cancel_handle(void *connection);
int dd_cancel(void *handle);
void dd_free_cancel(void *handle);
int dd_transaction(void *connection);
