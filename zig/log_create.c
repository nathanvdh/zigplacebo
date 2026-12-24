#include <libplacebo/log.h>

static pl_log (*const versioned_log_create)(int, const struct pl_log_params *) = pl_log_create;

#undef pl_log_create

pl_log pl_log_create(int api_ver, const struct pl_log_params *params)
{
    return versioned_log_create(api_ver, params);
}
