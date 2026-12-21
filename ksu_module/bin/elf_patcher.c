#include "kopatch.h"
#include <elf.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <dirent.h>
#include <sys/stat.h>
#include <sys/utsname.h>

static uint8_t *read_entire_file(const char *path, size_t *out_size) {
    FILE *fp = fopen(path, "rb");
    if (!fp) return NULL;

    if (fseek(fp, 0, SEEK_END) != 0) {
        fclose(fp);
        return NULL;
    }
    long sz = ftell(fp);
    if (sz <= 0) {
        fclose(fp);
        return NULL;
    }
    rewind(fp);

    uint8_t *buf = malloc((size_t)sz);
    if (!buf) {
        fclose(fp);
        return NULL;
    }

    if (fread(buf, 1, (size_t)sz, fp) != (size_t)sz) {
        free(buf);
        fclose(fp);
        return NULL;
    }

    fclose(fp);
    *out_size = (size_t)sz;
    return buf;
}

static bool find_elf_section(uint8_t *buf, size_t file_size, const char *sec_name, ElfSectionView *out) {
    if (file_size < EI_NIDENT || memcmp(buf, ELFMAG, SELFMAG) != 0) {
        return false;
    }

    uint8_t elf_class = buf[EI_CLASS];

    if (elf_class == ELFCLASS64) {
        if (file_size < sizeof(Elf64_Ehdr)) return false;
        Elf64_Ehdr *ehdr = (Elf64_Ehdr *)buf;
        if (ehdr->e_shoff == 0 || ehdr->e_shstrndx == SHN_UNDEF) return false;
        if (ehdr->e_shoff + (size_t)ehdr->e_shnum * sizeof(Elf64_Shdr) > file_size) return false;

        Elf64_Shdr *shdrs = (Elf64_Shdr *)(buf + ehdr->e_shoff);
        if (ehdr->e_shstrndx >= ehdr->e_shnum) return false;

        Elf64_Shdr *shstr = &shdrs[ehdr->e_shstrndx];
        if (shstr->sh_offset + shstr->sh_size > file_size) return false;
        const char *strtab = (const char *)(buf + shstr->sh_offset);
        for (uint16_t i = 0; i < ehdr->e_shnum; i++) {
            if (shdrs[i].sh_name >= shstr->sh_size) continue;
            const char *name = strtab + shdrs[i].sh_name;
            if (strcmp(name, sec_name) == 0) {
                if (shdrs[i].sh_offset + shdrs[i].sh_size > file_size) return false;
                out->data = buf + shdrs[i].sh_offset;
                out->size = (size_t)shdrs[i].sh_size;
                out->offset = (size_t)shdrs[i].sh_offset;
                return true;
            }
        }
    } else if (elf_class == ELFCLASS32) {
        if (file_size < sizeof(Elf32_Ehdr)) return false;
        Elf32_Ehdr *ehdr = (Elf32_Ehdr *)buf;
        if (ehdr->e_shoff == 0 || ehdr->e_shstrndx == SHN_UNDEF) return false;
        if (ehdr->e_shoff + (size_t)ehdr->e_shnum * sizeof(Elf32_Shdr) > file_size) return false;

        Elf32_Shdr *shdrs = (Elf32_Shdr *)(buf + ehdr->e_shoff);
        if (ehdr->e_shstrndx >= ehdr->e_shnum) return false;

        Elf32_Shdr *shstr = &shdrs[ehdr->e_shstrndx];
        if (shstr->sh_offset + shstr->sh_size > file_size) return false;
        const char *strtab = (const char *)(buf + shstr->sh_offset);

        for (uint16_t i = 0; i < ehdr->e_shnum; i++) {
            if (shdrs[i].sh_name >= shstr->sh_size) continue;
            const char *name = strtab + shdrs[i].sh_name;
            if (strcmp(name, sec_name) == 0) {
                if (shdrs[i].sh_offset + shdrs[i].sh_size > file_size) return false;
                out->data = buf + shdrs[i].sh_offset;
                out->size = (size_t)shdrs[i].sh_size;
                out->offset = (size_t)shdrs[i].sh_offset;
                return true;
            }
        }
    }

    return false;
}

static inline uint32_t read_le32(const uint8_t *p) {
    return (uint32_t)p[0] |
           ((uint32_t)p[1] << 8) |
           ((uint32_t)p[2] << 16) |
           ((uint32_t)p[3] << 24);
}

static inline void write_le32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xFF);
    p[1] = (uint8_t)((v >> 8) & 0xFF);
    p[2] = (uint8_t)((v >> 16) & 0xFF);
    p[3] = (uint8_t)((v >> 24) & 0xFF);
}

static inline void write_le64_from_u32(uint8_t *p, uint32_t v) {
    write_le32(p, v);
    write_le32(p + 4, 0);
}

static void harvest_ko_file(CrcTable *table, const char *ko_path) {
    size_t file_size = 0;
    uint8_t *buf = read_entire_file(ko_path, &file_size);
    if (!buf) return;

    ElfSectionView v_sec;
    if (find_elf_section(buf, file_size, "__versions", &v_sec) && v_sec.size >= 64) {
        size_t count = v_sec.size / 64;
        for (size_t i = 0; i < count; i++) {
            uint8_t *entry = v_sec.data + (i * 64);
            uint32_t crc = read_le32(entry);
            char name[57] = {0};
            memcpy(name, entry + 8, 56);
            if (name[0] != '\0') {
                crc_table_set(table, name, crc);
            }
        }
    }

    ElfSectionView ext_names, ext_crcs;
    if (find_elf_section(buf, file_size, "__version_ext_names", &ext_names) &&
        find_elf_section(buf, file_size, "__version_ext_crcs", &ext_crcs)) {
        size_t pos = 0;
        size_t idx = 0;
        size_t max_crcs = ext_crcs.size / 4;

        while (pos < ext_names.size && idx < max_crcs) {
            while (pos < ext_names.size && ext_names.data[pos] == '\0') {
                pos++;
            }
            if (pos >= ext_names.size) break;

            const char *sym = (const char *)(ext_names.data + pos);
            size_t len = strnlen(sym, ext_names.size - pos);
            if (len > 0) {
                uint32_t crc = read_le32(ext_crcs.data + (idx * 4));
                crc_table_set(table, sym, crc);
                idx++;
            }
            pos += len + 1;
        }
    }

    free(buf);
}

int harvest_directory(CrcTable *table, const char *dir_path) {
    DIR *dir = opendir(dir_path);
    if (!dir) return 0;

    struct dirent *ent;
    char fullpath[1024];
    while ((ent = readdir(dir)) != NULL) {
        if (strcmp(ent->d_name, ".") == 0 || strcmp(ent->d_name, "..") == 0) {
            continue;
        }

        snprintf(fullpath, sizeof(fullpath), "%s/%s", dir_path, ent->d_name);
        struct stat st;
        if (stat(fullpath, &st) != 0) continue;
        if (S_ISDIR(st.st_mode)) {
            harvest_directory(table, fullpath);
        } else if (S_ISREG(st.st_mode)) {
            size_t nlen = strlen(ent->d_name);
            if (nlen > 3 && strcmp(ent->d_name + nlen - 3, ".ko") == 0) {
                harvest_ko_file(table, fullpath);
            }
        }
    }

    closedir(dir);
    return 0;
}

static bool patch_vermagic_buffer(uint8_t *buf, size_t file_size, const char *new_release) {
    ElfSectionView modinfo;
    uint8_t *search_start = buf;
    size_t search_len = file_size;
    
    if (find_elf_section(buf, file_size, ".modinfo", &modinfo) && modinfo.size > 0) {
        search_start = modinfo.data;
        search_len = modinfo.size;
    }

    const char *prefix = "vermagic=";
    const size_t prefix_len = 9;
    uint8_t *found = NULL;

    for (size_t i = 0; i + prefix_len < search_len; i++) {
        if (memcmp(search_start + i, prefix, prefix_len) == 0) {
            found = search_start + i;
            break;
        }
    }

    if (!found) return false;

    size_t max_avail = search_len - (size_t)(found - search_start);
    size_t old_len = strnlen((const char *)found, max_avail);
    if (old_len >= max_avail) return false;

    char old_str[256];
    if (old_len >= sizeof(old_str)) return false;
    memcpy(old_str, found, old_len);
    old_str[old_len] = '\0';
    
    char *rest = old_str + prefix_len;
    char *space = strchr(rest, ' ');
    const char *suffix = space ? space : "";

    char new_str[256];
    int new_len = snprintf(new_str, sizeof(new_str), "vermagic=%s%s", new_release, suffix);
    if (new_len < 0 || (size_t)new_len > old_len) {
        fprintf(stderr, "vermagic too long: new=%d old=%zu\n", new_len, old_len);
        return false;
    }

    memcpy(found, new_str, (size_t)new_len);
    if ((size_t)new_len < old_len) {
        memset(found + new_len, 0, old_len - (size_t)new_len);
    }

    printf("patched vermagic: %s\n", new_str);
    return true;
}

static void disable_version_name(char *name) {
    if (name[0] != '\0')
        name[0] = '\001';
}

int patch_ko_file(const PatchConfig *cfg, const CrcTable *table, const CrcTable *critical) {
    size_t file_size = 0;
    uint8_t *buf = read_entire_file(cfg->input, &file_size);
    if (!buf) {
        fprintf(stderr, "failed to read input: %s\n", cfg->input);
        return 1;
    }

    int changed = 0;
    int skipped = 0;
    int missing = 0;
    int abi_bad = 0;

    ElfSectionView v_sec;
    if (find_elf_section(buf, file_size, "__versions", &v_sec) && v_sec.size >= 64) {
        size_t count = v_sec.size / 64;
        for (size_t i = 0; i < count; i++) {
            uint8_t *entry = v_sec.data + (i * 64);
            char name[57] = {0};
            memcpy(name, entry + 8, 56);
            if (name[0] == '\0') continue;

            uint32_t old_crc = read_le32(entry);
            uint32_t new_crc = 0;
            uint32_t dummy = 0;
            bool is_critical = critical && crc_table_get(critical, name, &dummy);
            if (!crc_table_get(table, name, &new_crc)) {
                if (is_critical || !cfg->prune_missing) {
                    fprintf(stderr, "%s: %s\n",
                            is_critical ? "missing critical CRC" : "missing CRC", name);
                    missing++;
                } else {
                    fprintf(stderr, "skipping unverified CRC: %s\n", name);
                    disable_version_name((char *)(entry + 8));
                    skipped++;
                }
            } else if (old_crc != new_crc) {
                if (is_critical) {
                    fprintf(stderr, "ABI MISMATCH: %s built against %08x, device has %08x\n",
                            name, old_crc, new_crc);
                    abi_bad++;
                }
                write_le64_from_u32(entry, new_crc);
                changed++;
            }
        }
    }
    
    ElfSectionView ext_names, ext_crcs;
    if (find_elf_section(buf, file_size, "__version_ext_names", &ext_names) &&
        find_elf_section(buf, file_size, "__version_ext_crcs", &ext_crcs)) {
        size_t pos = 0;
        size_t idx = 0;
        size_t max_crcs = ext_crcs.size / 4;

        while (pos < ext_names.size && idx < max_crcs) {
            while (pos < ext_names.size && ext_names.data[pos] == '\0') {
                pos++;
            }
            if (pos >= ext_names.size) break;

            const char *sym = (const char *)(ext_names.data + pos);
            size_t len = strnlen(sym, ext_names.size - pos);
            if (len > 0) {
                uint8_t *crc_ptr = ext_crcs.data + (idx * 4);
                uint32_t old_crc = read_le32(crc_ptr);
                uint32_t new_crc = 0;
                uint32_t dummy = 0;
                bool is_critical = critical && crc_table_get(critical, sym, &dummy);
                if (!crc_table_get(table, sym, &new_crc)) {
                    if (is_critical || !cfg->prune_missing) {
                        fprintf(stderr, "%s: %s\n",
                                is_critical ? "missing critical CRC" : "missing CRC", sym);
                        missing++;
                    } else {
                        fprintf(stderr, "skipping unverified CRC: %s\n", sym);
                        disable_version_name((char *)sym);
                        skipped++;
                    }
                } else if (old_crc != new_crc) {
                    if (is_critical) {
                        fprintf(stderr, "ABI MISMATCH: %s built against %08x, device has %08x\n",
                                sym, old_crc, new_crc);
                        abi_bad++;
                    }
                    write_le32(crc_ptr, new_crc);
                    changed++;
                }
                idx++;
            }
            pos += len + 1;
        }
    }

    printf("patched %d CRC entries; skipped %d; missing %d; abi-mismatch %d\n",
           changed, skipped, missing, abi_bad);
    if (abi_bad > 0 && !cfg->allow_abi_diff) {
        fprintf(stderr, "refusing: %d struct-sensitive symbol(s) changed CRC between the build kernel and this one.\n"
                        "The module would run against a different kernel ABI. Rebuild it with Module.symvers\n"
                        "generated from this kernel's source, or set ALLOW_ABI_DIFF=1 in config/device_profile.prop\n"
                        "if you accept that risk.\n", abi_bad);
        free(buf);
        return 5;
    }
    if (missing > 0 && (cfg->strict || cfg->prune_missing)) {
        fprintf(stderr, "strict mode: refusing to accept missing CRCs\n");
        free(buf);
        return 2;
    }
    
    if (!cfg->no_vermagic) {
        struct utsname uts;
        const char *target_vermagic = cfg->vermagic;
        if (!target_vermagic || !*target_vermagic) {
            if (uname(&uts) != 0) {
                fprintf(stderr, "uname failed\n");
                free(buf);
                return 3;
            }
            target_vermagic = uts.release;
        }

        if (!patch_vermagic_buffer(buf, file_size, target_vermagic)) {
            fprintf(stderr, "vermagic patch failed\n");
            free(buf);
            return 3;
        }
    }
    
    FILE *out_fp = fopen(cfg->output, "wb");
    if (!out_fp) {
        fprintf(stderr, "failed to open output: %s\n", cfg->output);
        free(buf);
        return 1;
    }

    if (fwrite(buf, 1, file_size, out_fp) != file_size) {
        fprintf(stderr, "failed to write output: %s\n", cfg->output);
        fclose(out_fp);
        free(buf);
        return 1;
    }

    fclose(out_fp);
    free(buf);
    return 0;
}

int ko_info(const char *path, const char *key) {
    size_t file_size = 0;
    uint8_t *buf = read_entire_file(path, &file_size);
    if (!buf) return 1;

    ElfSectionView mi;
    if (!find_elf_section(buf, file_size, ".modinfo", &mi) || mi.size == 0) {
        free(buf);
        return 1;
    }

    size_t klen = key ? strlen(key) : 0;
    int found = 0;
    size_t pos = 0;
    while (pos < mi.size) {
        const char *entry = (const char *)(mi.data + pos);
        size_t len = strnlen(entry, mi.size - pos);
        if (len > 0) {
            if (!key) {
                printf("%s\n", entry);
                found = 1;
            } else if (len > klen && entry[klen] == '=' && strncmp(entry, key, klen) == 0) {
                printf("%s\n", entry + klen + 1);
                found = 1;
                break;
            }
        }
        pos += len + 1;
    }
    free(buf);
    return found ? 0 : 4;
}
