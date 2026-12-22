#include "kopatch.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>

static uint32_t hash_symbol(const char *str) {
    uint32_t hash = 2166136261u;
    while (*str) {
        hash ^= (uint8_t)(*str++);
        hash *= 16777619u;
    }
    return hash % CRC_HASH_SIZE;
}

void crc_table_init(CrcTable *table) {
    memset(table->buckets, 0, sizeof(table->buckets));
}

void crc_table_free(CrcTable *table) {
    for (int i = 0; i < CRC_HASH_SIZE; i++) {
        CrcEntry *curr = table->buckets[i];
        while (curr) {
            CrcEntry *next = curr->next;
            free(curr->symbol);
            free(curr);
            curr = next;
        }
        table->buckets[i] = NULL;
    }
}

void crc_table_set(CrcTable *table, const char *symbol, uint32_t crc) {
    if (!symbol || !*symbol) return;
    uint32_t idx = hash_symbol(symbol);
    CrcEntry *curr = table->buckets[idx];
    while (curr) {
        if (strcmp(curr->symbol, symbol) == 0) {
            curr->crc = crc;
            return;
        }
        curr = curr->next;
    }

    CrcEntry *node = malloc(sizeof(CrcEntry));
    if (!node) return;
    node->symbol = strdup(symbol);
    node->crc = crc;
    node->next = table->buckets[idx];
    table->buckets[idx] = node;
}

bool crc_table_get(const CrcTable *table, const char *symbol, uint32_t *out_crc) {
    if (!symbol || !*symbol) return false;
    uint32_t idx = hash_symbol(symbol);
    CrcEntry *curr = table->buckets[idx];
    while (curr) {
        if (strcmp(curr->symbol, symbol) == 0) {
            if (out_crc) *out_crc = curr->crc;
            return true;
        }
        curr = curr->next;
    }
    return false;
}

void crc_table_merge(CrcTable *dst, const CrcTable *src) {
    for (int i = 0; i < CRC_HASH_SIZE; i++) {
        for (const CrcEntry *e = src->buckets[i]; e; e = e->next)
            crc_table_set(dst, e->symbol, e->crc);
    }
}

int crc_table_load_map(CrcTable *table, const char *filepath) {
    FILE *fp = fopen(filepath, "r");
    if (!fp) return 0;

    char line[512];
    while (fgets(line, sizeof(line), fp)) {
        char *p = line;
        while (isspace((unsigned char)*p)) p++;
        if (*p == '\0' || *p == '#') continue;

        char sym[256] = {0};
        char val_str[64] = {0};
        if (sscanf(p, "%255s %63s", sym, val_str) == 2) {
            char *endptr = NULL;
            unsigned long val = strtoul(val_str, &endptr, 16);
            if (endptr != val_str) {
                crc_table_set(table, sym, (uint32_t)val);
            }
        }
    }

    fclose(fp);
    return 0;
}
