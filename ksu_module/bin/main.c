#include "kopatch.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

static void print_usage(void) {
    fprintf(stderr,
            "usage: kopatch patch INPUT.ko -o OUTPUT.ko "
            "[--crc-map F] [--module-dir D] [--extra-crcs F] "
            "[--vermagic R] [--no-vermagic] [--strict] "
            "[--critical F] [--prune-missing]\n"
            "       kopatch info FILE.ko [KEY]\n");
}

int main(int argc, char **argv) {
    if (argc >= 3 && strcmp(argv[1], "info") == 0)
        return ko_info(argv[2], argc >= 4 ? argv[3] : NULL);

    PatchConfig cfg;
    memset(&cfg, 0, sizeof(cfg));

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "patch") == 0) {
            continue;
        } else if (strcmp(argv[i], "-o") == 0 || strcmp(argv[i], "--output") == 0) {
            if (++i >= argc) { print_usage(); return 1; }
            cfg.output = argv[i];
        } else if (strcmp(argv[i], "--crc-map") == 0) {
            if (++i >= argc) { print_usage(); return 1; }
            if (cfg.crc_map_count < MAX_PATHS)
                cfg.crc_maps[cfg.crc_map_count++] = argv[i];
        } else if (strcmp(argv[i], "--module-dir") == 0) {
            if (++i >= argc) { print_usage(); return 1; }
            if (cfg.module_dir_count < MAX_PATHS)
                cfg.module_dirs[cfg.module_dir_count++] = argv[i];
        } else if (strcmp(argv[i], "--extra-crcs") == 0) {
            if (++i >= argc) { print_usage(); return 1; }
            if (cfg.extra_crc_count < MAX_PATHS)
                cfg.extra_crcs[cfg.extra_crc_count++] = argv[i];
        } else if (strcmp(argv[i], "--vermagic") == 0) {
            if (++i >= argc) { print_usage(); return 1; }
            cfg.vermagic = argv[i];
        } else if (strcmp(argv[i], "--no-vermagic") == 0) {
            cfg.no_vermagic = true;
        } else if (strcmp(argv[i], "--strict") == 0) {
            cfg.strict = true;
        } else if (strcmp(argv[i], "--critical") == 0) {
            if (++i >= argc) { print_usage(); return 1; }
            cfg.critical_map = argv[i];
        } else if (strcmp(argv[i], "--prune-missing") == 0) {
            cfg.prune_missing = true;
        } else if (argv[i][0] == '-') {
            fprintf(stderr, "unknown option: %s\n", argv[i]);
            return 1;
        } else {
            if (!cfg.input) {
                cfg.input = argv[i];
            } else {
                fprintf(stderr, "unexpected argument: %s\n", argv[i]);
                return 1;
            }
        }
    }

    if (!cfg.input || !cfg.output) {
        print_usage();
        return 1;
    }

    struct stat st;
    if (stat(cfg.input, &st) != 0 || !S_ISREG(st.st_mode)) {
        fprintf(stderr, "input not found: %s\n", cfg.input);
        return 1;
    }

    CrcTable harvest;
    crc_table_init(&harvest);
    for (int i = 0; i < cfg.module_dir_count; i++) {
        harvest_directory(&harvest, cfg.module_dirs[i]);
    }

    CrcTable table;
    crc_table_init(&table);

    for (int i = 0; i < cfg.crc_map_count; i++) {
        crc_table_load_map(&table, cfg.crc_maps[i]);
    }

    for (int i = 0; i < cfg.extra_crc_count; i++) {
        crc_table_load_map(&table, cfg.extra_crcs[i]);
    }

    // Harvested values always win for non-critical symbols. Critical symbols
    // are looked up in the harvest table only, so no map can pin them.
    crc_table_merge(&table, &harvest);

    CrcTable critical;
    crc_table_init(&critical);
    if (cfg.critical_map)
        crc_table_load_map(&critical, cfg.critical_map);

    int rc = patch_ko_file(&cfg, &table, cfg.critical_map ? &critical : NULL, &harvest);
    crc_table_free(&critical);
    crc_table_free(&table);
    crc_table_free(&harvest);
    return rc;
}
