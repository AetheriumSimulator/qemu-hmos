/* Host-only regression harness for the minimal OHOS TPM2 backend patch. */
#include <assert.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef void Error;

typedef struct TPMBackendCmd {
    uint8_t locty;
    const uint8_t *in;
    uint32_t in_len;
    uint8_t *out;
    uint32_t out_len;
    bool selftest_done;
} TPMBackendCmd;

static int g_force_random_fail = 0;
static int g_random_call_count = 0;
static size_t g_last_random_len = 0;

static int qemu_guest_getrandom(void *buf, size_t len, Error **errp)
{
    (void)errp;
    g_random_call_count++;
    g_last_random_len = len;

    if (len == 0) {
        /* Guard: handler must never pass a zero-length buffer here. */
        return -1;
    }

    if (g_force_random_fail) {
        return -1;
    }

    FILE *f = fopen("/dev/urandom", "rb");
    if (!f) {
        return -1;
    }
    size_t got = fread(buf, 1, len, f);
    fclose(f);
    return (got == len) ? 0 : -1;
}

#define __OHOS__ 1
#include "tpm2_minimal.c"

static void test_get_random_distinct(void)
{
    uint8_t req_getrandom[12] = {
        0x80, 0x01, 0x00, 0x00, 0x00, 0x0c,
        0x00, 0x00, 0x01, 0x7b, 0x00, 0x10
    };
    uint8_t out1[64];
    uint8_t out2[64];
    memset(out1, 0xaa, sizeof(out1));
    memset(out2, 0xbb, sizeof(out2));

    g_force_random_fail = 0;
    g_random_call_count = 0;

    TPMBackendCmd cmd1 = {
        .locty = 0,
        .in = req_getrandom,
        .in_len = sizeof(req_getrandom),
        .out = out1,
        .out_len = sizeof(out1),
        .selftest_done = false,
    };
    TPMBackendCmd cmd2 = {
        .locty = 0,
        .in = req_getrandom,
        .in_len = sizeof(req_getrandom),
        .out = out2,
        .out_len = sizeof(out2),
        .selftest_done = false,
    };

    tpm_hmos_handle_tpm2_minimal(&cmd1);
    tpm_hmos_handle_tpm2_minimal(&cmd2);

    assert(g_random_call_count == 2);
    assert(g_last_random_len == 16);

    assert(tpm_hmos_be16(out1 + 0) == TPM2_ST_NO_SESSIONS);
    assert(tpm_hmos_be32(out1 + 2) == 28);
    assert(tpm_hmos_be32(out1 + 6) == TPM2_RC_SUCCESS);
    assert(tpm_hmos_be16(out1 + 10) == 16);

    assert(tpm_hmos_be16(out2 + 0) == TPM2_ST_NO_SESSIONS);
    assert(tpm_hmos_be32(out2 + 2) == 28);
    assert(tpm_hmos_be32(out2 + 6) == TPM2_RC_SUCCESS);
    assert(tpm_hmos_be16(out2 + 10) == 16);

    assert(memcmp(out1 + 12, out2 + 12, 16) != 0);
}

static void test_unknown_command_rejected(void)
{
    uint8_t req_unknown[10] = {
        0x80, 0x01, 0x00, 0x00, 0x00, 0x0a,
        0x00, 0x00, 0x01, 0x82
    };
    uint8_t out[32];
    memset(out, 0xcc, sizeof(out));

    TPMBackendCmd cmd = {
        .locty = 0,
        .in = req_unknown,
        .in_len = sizeof(req_unknown),
        .out = out,
        .out_len = sizeof(out),
        .selftest_done = false,
    };

    tpm_hmos_handle_tpm2_minimal(&cmd);

    assert(tpm_hmos_be16(out + 0) == TPM2_ST_NO_SESSIONS);
    assert(tpm_hmos_be32(out + 2) == 10);
    assert(tpm_hmos_be32(out + 6) == TPM2_RC_COMMAND_CODE);
    assert(tpm_hmos_be32(out + 6) == 0x00000143u);
}

static void test_supported_commands_succeed(void)
{
    uint8_t req_startup[12] = {
        0x80, 0x01, 0x00, 0x00, 0x00, 0x0c,
        0x00, 0x00, 0x01, 0x44, 0x00, 0x00
    };
    uint8_t req_selftest[11] = {
        0x80, 0x01, 0x00, 0x00, 0x00, 0x0b,
        0x00, 0x00, 0x01, 0x43, 0x01
    };
    uint8_t out[32];

    TPMBackendCmd cmd_startup = {
        .in = req_startup,
        .in_len = sizeof(req_startup),
        .out = out,
        .out_len = sizeof(out),
    };
    tpm_hmos_handle_tpm2_minimal(&cmd_startup);
    assert(tpm_hmos_be16(out + 0) == TPM2_ST_NO_SESSIONS);
    assert(tpm_hmos_be32(out + 2) == 10);
    assert(tpm_hmos_be32(out + 6) == TPM2_RC_SUCCESS);

    TPMBackendCmd cmd_selftest = {
        .in = req_selftest,
        .in_len = sizeof(req_selftest),
        .out = out,
        .out_len = sizeof(out),
    };
    tpm_hmos_handle_tpm2_minimal(&cmd_selftest);
    assert(tpm_hmos_be16(out + 0) == TPM2_ST_NO_SESSIONS);
    assert(tpm_hmos_be32(out + 2) == 10);
    assert(tpm_hmos_be32(out + 6) == TPM2_RC_SUCCESS);
}

static void test_get_random_zero_length_and_clamping(void)
{
    /* Case 1: want == 0 -> must not call qemu_guest_getrandom */
    uint8_t req_zero[12] = {
        0x80, 0x01, 0x00, 0x00, 0x00, 0x0c,
        0x00, 0x00, 0x01, 0x7b, 0x00, 0x00
    };
    uint8_t out[32];
    memset(out, 0xdd, sizeof(out));
    g_force_random_fail = 0;
    g_random_call_count = 0;

    TPMBackendCmd cmd_zero = {
        .in = req_zero,
        .in_len = sizeof(req_zero),
        .out = out,
        .out_len = sizeof(out),
    };
    tpm_hmos_handle_tpm2_minimal(&cmd_zero);
    assert(g_random_call_count == 0);
    assert(tpm_hmos_be16(out + 0) == TPM2_ST_NO_SESSIONS);
    assert(tpm_hmos_be32(out + 2) == 12);
    assert(tpm_hmos_be32(out + 6) == TPM2_RC_SUCCESS);
    assert(tpm_hmos_be16(out + 10) == 0);

    /* Case 2: out_len == 12 (can == 0) with want == 16 -> n == 0, must not call qemu_guest_getrandom */
    uint8_t req_16[12] = {
        0x80, 0x01, 0x00, 0x00, 0x00, 0x0c,
        0x00, 0x00, 0x01, 0x7b, 0x00, 0x10
    };
    uint8_t out_small[12];
    memset(out_small, 0xee, sizeof(out_small));
    g_random_call_count = 0;

    TPMBackendCmd cmd_small = {
        .in = req_16,
        .in_len = sizeof(req_16),
        .out = out_small,
        .out_len = sizeof(out_small),
    };
    tpm_hmos_handle_tpm2_minimal(&cmd_small);
    assert(g_random_call_count == 0);
    assert(tpm_hmos_be16(out_small + 0) == TPM2_ST_NO_SESSIONS);
    assert(tpm_hmos_be32(out_small + 2) == 12);
    assert(tpm_hmos_be32(out_small + 6) == TPM2_RC_SUCCESS);
    assert(tpm_hmos_be16(out_small + 10) == 0);

    /* Case 3: want == 32, out_len == 20 -> clamped to 8 bytes */
    uint8_t req_32[12] = {
        0x80, 0x01, 0x00, 0x00, 0x00, 0x0c,
        0x00, 0x00, 0x01, 0x7b, 0x00, 0x20
    };
    uint8_t out_clamp[20];
    memset(out_clamp, 0x55, sizeof(out_clamp));
    g_random_call_count = 0;

    TPMBackendCmd cmd_clamp = {
        .in = req_32,
        .in_len = sizeof(req_32),
        .out = out_clamp,
        .out_len = sizeof(out_clamp),
    };
    tpm_hmos_handle_tpm2_minimal(&cmd_clamp);
    assert(g_random_call_count == 1);
    assert(g_last_random_len == 8);
    assert(tpm_hmos_be16(out_clamp + 0) == TPM2_ST_NO_SESSIONS);
    assert(tpm_hmos_be32(out_clamp + 2) == 20);
    assert(tpm_hmos_be32(out_clamp + 6) == TPM2_RC_SUCCESS);
    assert(tpm_hmos_be16(out_clamp + 10) == 8);
}

static void test_get_random_failure_returns_rc_failure(void)
{
    uint8_t req_getrandom[12] = {
        0x80, 0x01, 0x00, 0x00, 0x00, 0x0c,
        0x00, 0x00, 0x01, 0x7b, 0x00, 0x10
    };
    uint8_t out[64];
    memset(out, 0x99, sizeof(out));

    g_force_random_fail = 1;
    g_random_call_count = 0;

    TPMBackendCmd cmd = {
        .in = req_getrandom,
        .in_len = sizeof(req_getrandom),
        .out = out,
        .out_len = sizeof(out),
    };
    tpm_hmos_handle_tpm2_minimal(&cmd);

    assert(g_random_call_count == 1);
    assert(tpm_hmos_be16(out + 0) == TPM2_ST_NO_SESSIONS);
    assert(tpm_hmos_be32(out + 2) == 10);
    assert(tpm_hmos_be32(out + 6) == TPM2_RC_FAILURE);
    assert(tpm_hmos_be32(out + 6) == 0x00000101u);

    g_force_random_fail = 0;
}

int main(void)
{
    test_get_random_distinct();
    test_unknown_command_rejected();
    test_supported_commands_succeed();
    test_get_random_zero_length_and_clamping();
    test_get_random_failure_returns_rc_failure();
    return 0;
}
