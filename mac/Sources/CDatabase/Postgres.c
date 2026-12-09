#include "CDatabase.h"
#include <dlfcn.h>
#include <pthread.h>

static const char *default_library_paths[] = {
#include "PostgresLibraryPaths.inc"
};

static void *library;
static pthread_mutex_t load_lock = PTHREAD_MUTEX_INITIALIZER;
#define DECLARE(ret, name, args) static ret (*p_##name) args
DECLARE(void *, PQconnectdb, (const char *));
DECLARE(int, PQstatus, (void *));
DECLARE(char *, PQerrorMessage, (void *));
DECLARE(void, PQfinish, (void *));
DECLARE(int, PQsendQuery, (void *, const char *));
DECLARE(int, PQsetSingleRowMode, (void *));
DECLARE(void *, PQgetResult, (void *));
DECLARE(int, PQresultStatus, (void *));
DECLARE(int, PQnfields, (void *));
DECLARE(int, PQntuples, (void *));
DECLARE(char *, PQfname, (void *, int));
DECLARE(int, PQgetisnull, (void *, int, int));
DECLARE(char *, PQgetvalue, (void *, int, int));
DECLARE(char *, PQresultErrorMessage, (void *));
DECLARE(char *, PQcmdStatus, (void *));
DECLARE(void, PQclear, (void *));
DECLARE(void *, PQgetCancel, (void *));
DECLARE(int, PQcancel, (void *, char *, int));
DECLARE(void, PQfreeCancel, (void *));
DECLARE(int, PQtransactionStatus, (void *));

// Resolve the complete ABI before publishing the library to other database sessions.
int dd_load_postgres(const char *path) {
    pthread_mutex_lock(&load_lock);
    if (library) { pthread_mutex_unlock(&load_lock); return 1; }
    void *candidate = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (!candidate) { pthread_mutex_unlock(&load_lock); return 0; }
#define LOAD(name) p_##name = dlsym(candidate, #name); if (!p_##name) goto failed
    LOAD(PQconnectdb); LOAD(PQstatus); LOAD(PQerrorMessage); LOAD(PQfinish);
    LOAD(PQsendQuery); LOAD(PQsetSingleRowMode); LOAD(PQgetResult);
    LOAD(PQresultStatus); LOAD(PQnfields); LOAD(PQntuples); LOAD(PQfname);
    LOAD(PQgetisnull); LOAD(PQgetvalue); LOAD(PQresultErrorMessage);
    LOAD(PQcmdStatus); LOAD(PQclear); LOAD(PQgetCancel); LOAD(PQcancel);
    LOAD(PQfreeCancel); LOAD(PQtransactionStatus);
    library = candidate;
    pthread_mutex_unlock(&load_lock);
    return 1;
failed:
    dlclose(candidate);
    pthread_mutex_unlock(&load_lock);
    return 0;
}

int dd_load_default_postgres(void) {
    for (size_t i = 0; i < sizeof(default_library_paths) / sizeof(default_library_paths[0]); ++i) {
        if (dd_load_postgres(default_library_paths[i])) return 1;
    }
    return 0;
}

void *dd_connect(const char *s) { return p_PQconnectdb(s); }
int dd_status(void *c) { return p_PQstatus(c); }
const char *dd_error(void *c) { return p_PQerrorMessage(c); }
void dd_finish(void *c) { p_PQfinish(c); }
int dd_send(void *c, const char *s) { return p_PQsendQuery(c, s); }
int dd_single_rows(void *c) { return p_PQsetSingleRowMode(c); }
void *dd_result(void *c) { return p_PQgetResult(c); }
int dd_result_status(void *r) { return p_PQresultStatus(r); }
int dd_columns(void *r) { return p_PQnfields(r); }
int dd_rows(void *r) { return p_PQntuples(r); }
const char *dd_column(void *r, int i) { return p_PQfname(r, i); }
int dd_is_null(void *r, int i, int j) { return p_PQgetisnull(r, i, j); }
const char *dd_value(void *r, int i, int j) { return p_PQgetvalue(r, i, j); }
const char *dd_result_error(void *r) { return p_PQresultErrorMessage(r); }
const char *dd_command(void *r) { return p_PQcmdStatus(r); }
void dd_clear(void *r) { p_PQclear(r); }
void *dd_cancel_handle(void *c) { return p_PQgetCancel(c); }
int dd_cancel(void *h) { char error[256]; return p_PQcancel(h, error, sizeof(error)); }
void dd_free_cancel(void *h) { p_PQfreeCancel(h); }
int dd_transaction(void *c) { return p_PQtransactionStatus(c); }
