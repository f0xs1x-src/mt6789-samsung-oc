#ifndef KOPATCH_H
#define KOPATCH_H

#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>

#define MAX_PATHS 32
#define CRC_HASH_SIZE 4096

typedef struct {
    const char *input;
    const char *output;
    const char *crc_maps[MAX_PATHS];
    int crc_map_count;
    const char *module_dirs[MAX_PATHS];
    int module_dir_count;
    const char *extra_crcs[MAX_PATHS];
    int extra_crc_count;
    const char *vermagic;
    bool no_vermagic;
    bool strict;
    const char *critical_map;
    bool prune_missing;
} PatchConfig;

typedef struct CrcEntry {
    char *symbol;
    uint32_t crc;
    struct CrcEntry *next;
} CrcEntry;

typedef struct {
    CrcEntry *buckets[CRC_HASH_SIZE];
} CrcTable;

typedef struct {
    uint8_t *data;
    size_t size;
    size_t offset;
} ElfSectionView;

void crc_table_init(CrcTable *table);
void crc_table_free(CrcTable *table);
void crc_table_set(CrcTable *table, const char *symbol, uint32_t crc);
bool crc_table_get(const CrcTable *table, const char *symbol, uint32_t *out_crc);
int crc_table_load_map(CrcTable *table, const char *filepath);
void crc_table_merge(CrcTable *dst, const CrcTable *src);
int harvest_directory(CrcTable *table, const char *dir_path);
int patch_ko_file(const PatchConfig *cfg, const CrcTable *table, const CrcTable *critical,
                  const CrcTable *harvest);
int ko_info(const char *path, const char *key);

#endif
