# Catatan teknis MT6789 Samsung (One UI 9)

Catatan hasil uji dan temuan pada keluarga Samsung MT6789 (Helio G99) yang
memakai One UI 9 / Linux 6.12. Cara pakai ada di `README.md`.

## Cakupan device

| Model | Device | Status |
|---|---|---|
| `SM-A075*` | Galaxy A07 4G | diuji (unit pengembangan) |
| `SM-A155*` | Galaxy A15 4G | belum diuji |
| `SM-A165*` | Galaxy A16 4G | belum diuji |
| `SM-A175*` | Galaxy A17 4G | belum diuji |
| `SM-A245*` | Galaxy A24 4G | belum diuji |

Semua angka di dokumen ini berasal dari unit A07 4G. Device lain memakai SoC dan
driver vendor yang sama, tetapi tabel DVFS, OPP, AVS, dan kebijakan thermal-nya
tidak otomatis sama.

## HP uji

- Model `SM-A075F`, One UI `90000` (major 9)
- Kernel `6.12.69-android16-6-abA075FXXU7DZJ5-4k`
- SoC MT6789 (Helio G99), 6x A55 + 2x A76
- CPU stock: little 2000000 kHz, big 2200000 kHz
- GPU working table: 38 OPP, stock teratas 1003000 kHz @ 76250
- GPU signed table: 45 OPP, teratas 1100000 kHz @ 80000
- Root: KernelSU lewat temproot, `/data/adb/ksu/bin/ksud`

## Kenapa satu `.ko` bisa jalan di beberapa device

1. **Tanpa alamat hardcode.** Driver yang dipakai (cpufreq-hw MediaTek, mtk
   gpufreq, `fhctl:mtk_fh_set_rate`, GED) dicari lewat nama symbol, bukan offset
   tetap. Selama symbol-nya ada di kernel device itu, jalurnya sama.
2. **Vermagic ditulis ulang per device.** `insmod` menolak modul yang
   `vermagic`-nya beda dengan `uname -r`. `system/bin/kopatch` menulis ulang string
   `vermagic=` di `.modinfo` memakai `uname -r` device (`--vermagic RELEASE`,
   atau `--no-vermagic`).
3. **CRC dipanen dari device itu sendiri.** `kopatch` membaca CRC dari `.ko`
   stock di `/vendor/lib/modules` dan `/vendor_dlkm/lib/modules`, lalu
   menulisnya ke `__versions` dan extended version table. Nilai CRC hasil
   build tidak menentukan untuk symbol yang tersedia di HP.
4. **Non-critical yang tidak ada di stok dilewati.** Dengan `--prune-missing`,
   symbol non-critical yang tidak ditemukan di `.ko` stock mana pun versinya
   dinonaktifkan sehingga kernel resolve by name, bukan dipaksa memakai CRC
   satu firmware untuk semua HP.
5. **Gagal-tertutup hanya bila symbol critical tidak ditemukan.** `--strict`
   menolak kalau symbol di `critical_syms.map` (termasuk `module_layout`) tidak
   ada di hasil harvest `.ko` stock. CRC hasil compile tidak dibandingkan; yang
   ditulis selalu CRC dari HP. `config/Module.symvers` hanya tabel symbol untuk
   modpost agar bagian versi terbentuk, bukan nilai yang harus cocok dengan
   firmware tertentu. Varian paket per-device dari UltraLemon (A15/A16/A17/A24)
   hanya berbeda di gate model dan sudah digabung ke satu `EXPECTED_MODELS`.

## Yang tetap beda per device

- **Tabel DVFS/OPP.** Jumlah baris LUT little/big dan tabel GPU dibaca saat
  runtime (`nr_opp`, `working_table`), jadi tidak perlu di-hardcode, tetapi
  clock stock dan jumlah OPP tiap device bisa berbeda. Cek dulu dengan
  `cpu_lut_table` sebelum menaikkan target.
- **AVS/voltase chip.** `gpu_auto_volt.sh` membaca tabel signed runtime chip
  (baris 0 diabaikan karena ditimpa OC live) lalu mengekstrapolasi base 1.1 GHz
  dari dua baris teratas yang tersisa; fallback memakai snapshot stock terhadap
  anchor vendor. Yang masih
  hardcode adalah `CPU_BIG_STOCK_VOLT_RAW=77500` dan `GPU_TARGET_VOLT` (fallback
  kalau anchor tidak ada) — keduanya angka A07.
- **`extra_crcs.map`.** Kosong untuk build bersama. Isinya hanya fallback
  opsional untuk symbol yang tidak ditemukan di harvest; nilai harvest selalu
  menang, dan symbol critical wajib berasal dari harvest device, bukan file ini.
- **EM/power table dan thermal policy.** `patch_em_table()` hanya mengubah
  `frequency` state teratas, bukan `power`/`cost`, dan tabel itu tidak direstore
  saat unload. Perilaku throttling tiap device tetap ditentukan firmware.

## Cara verifikasi di device lain (read-only dulu)

1. `su -c "sh /data/adb/modules/<folder>/scripts/verify.sh"` setelah install; lihat
   `state/load.log`: harus ada `re-patched OK for <uname -r>` dan `module: loaded`.
2. Dump tabel CPU: `cat /sys/module/overclock_mt6789/parameters/cpu_lut_table`,
   cocokkan `sw_freq(RAM)` vs `hw_freq(MMIO)` (harus `OK`) dan catat `nr_opp`,
   clock stock row 0, serta voltase LUT-nya.
3. Dump tabel GPU: `cat /sys/module/overclock_mt6789/parameters/gpu_signed_opp_table`
   dan tabel working; bandingkan clock stock teratas dan voltasenya dengan angka
   A07 di bawah.
4. Baru setelah itu coba `AUTO_APPLY=0` lalu apply manual satu step (GPU 1.1 GHz,
   little stock+100 MHz) sambil memantau `dmesg` dan suhu.

## GPU

Model voltase (dihitung `gpu_auto_volt.sh`):

```text
base_1.1GHz = ekstrapolasi chip pada 1.1 GHz dari tabel signed runtime
V(target)   = base_1.1GHz + ceil((target - 1.1 GHz) * step / 100 MHz)
```

Tabel signed runtime sudah berisi penyesuaian AVS/aging tiap chip. Baris 0
diabaikan karena akses OC live menimpa baris itu; dua baris teratas yang
tersisa di bawah 1.1 GHz dipakai untuk base dan kemiringan. Step default 5000
raw (50 mV) per 100 MHz; kalau kemiringan chip lebih curam, kemiringan itu yang
dipakai dengan batas 75 mV per 100 MHz. Target kHz dipakai proporsional (tidak
dibulatkan ke bucket 100 MHz), lalu hasil dibulatkan ke atas ke step PMIC 625
raw. Kalau tabel signed runtime tidak bisa dibaca, dipakai snapshot stock
(`state/gpu_stock_anchor` / `state/gpu_stock_table`, atau file lama di root
modul) terhadap anchor worst-case vendor 1003000 kHz -> 85625 dan 1100000 kHz
-> 90000.

Hasil di HP uji:

| Clock | Voltase | Hasil |
|---|---|---|
| 1.1 GHz | 80625 (806.25 mV) | stabil |
| 1.2 GHz | 85625 (856.25 mV) | stabil, 60 s WebGL (diuji di 85000) |
| 1.3 GHz | 90625 (906.25 mV) | stabil, 30 s WebGL (diuji di 90000) |
| 1.4 GHz | 95625 (956.25 mV) | stabil, 60 s WebGL, `vgpu=956250`, AP 46.5 -> 49.9 C |
| 1.5 GHz | 100000 (1000.00 mV) | 20 s WebGL, tanpa fault |
| 1.6 GHz | 100000 (1000.00 mV) | 20 s WebGL, tanpa fault |
| 1.65 GHz | 100000 (1000.00 mV) | batas atas aman, tanpa fault |
| 1.7 GHz | ditolak helper | manual 1.7 GHz memicu Mali job fault `0x4002` + GPU reset |

Model linear butuh 100625 untuk 1.5 GHz, jadi mulai 1.5 GHz sampai batas aman
1.65 GHz di-clamp ke batas keras driver, 100000 raw (1000.00 mV,
`VGPU_MAX_VOLT`). Regulator `vgpu`/`vsram_gpu` sebenarnya mendukung sampai
1293750 uV, tetapi menaikkan batas itu butuh rebuild atau patch driver GPU.
Manual 1.7 GHz pernah diuji dan memicu Mali job fault `0x4002` + GPU reset,
jadi helper menolak target di atas 1.65 GHz.

### Cek voltase langsung

- Idle (OPP 37): `390000 kHz`, raw `57500/75000`, regulator terbaca
  `vgpu=575000 uV`, `vsram_gpu=750000 uV`.
- OPP 0 dipaksa sementara lewat GED `custom_boost_gpu_freq=0`:
  `Freq 1100000, Volt 80000, Vsram 80000`, regulator `vgpu=800000 uV`,
  `vsram_gpu=800000 uV`.
- Setelah tes `custom_boost_gpu_freq` dikembalikan ke `37`.

Jadi satuan raw = 10 uV (80000 = 800 mV) dan regulator memang mengeluarkan
tegangan itu saat OPP 0 aktif. Saat idle GPU tetap di 390 MHz / 575 mV.

## CPU

`apply_oc.sh` membulatkan target ke bawah ke 100 MHz dan bergerak satu step
100 MHz, naik maupun turun. Di mode `CPU_VOLT_AUTO=1` setiap step ditulis
dengan voltage writer aktif: modul menulis clock step itu dan voltase turunannya
dalam satu update LUT row 0, lalu writer dimatikan lagi. Voltase little
diturunkan dari baris 1 dan 3 LUT chip; big di-pin ke 77500 (stock).

| Profil | LUT / rail | Hasil |
|---|---|---|
| 2.3 little / 2.5 big | 91250 (912.5 mV) / 77500 (762.5 mV) | 60 s all-core, bertahan sampai AP ~50 C |
| 2.4 little / 2.5 big | 93750 (937.5 mV) / 77500 | 60 s all-core, bertahan sampai AP ~50 C |
| 2.4 / 2.5, soak 8 core 30 s | vproc11 = 937500 | thermal menurunkan ke 1.9/2.1 GHz di AP ~47 C, tanpa freeze |
| 2.5 little | 96875 (vproc11 = 968750) | sampai 2.5 GHz beberapa detik, lalu turun ke 1.9 GHz |
| 2.6 little (lompatan 2.0 -> 2.6, 6 step) | 99375 | sampai 2.6 GHz, cap 1.9 GHz yang sama, tanpa crash |
| 2.6 big | LUT big 77500 | hard reset |

Satu kali tulis voltase little menaikkan `vproc11` dari 825000 ke 912500 saat
beban dan bertahan di soak all-core 60 detik. `vproc12` (big) tetap 762500:
menulis field voltase LUT big tidak menggerakkan rail itu karena dikelola
EEM/MCUPM.

OPP teratas little (2.4 ke atas) berperilaku seperti boost OPP. Setelah
beberapa detik beban multi-core, hardware/EEM menurunkan cluster ke baris stock
1.9 GHz walaupun AP masih dingin (~42 C), sementara `scaling_max_freq` tetap di
nilai yang diminta. Ini cap yang halus, bukan crash. Thermal policy juga mulai
menurunkan cluster ke 1.9/2.1 GHz saat AP sudah hangat (sekitar 45 sampai
50 C, tergantung ambient dan beban sebelumnya).

Big 2.8 GHz tidak bisa: `MAX_OC_ABSOLUTE_KHZ` di `.ko` adalah `2704000`, jadi
target di atasnya ditolak `-ERANGE` sebelum menyentuh hardware. Menaikkannya
butuh rebuild, dan 2.6 GHz saja sudah hard reset.

## Yang belum tersedia

- Tidak ada `/dev/mem`, jadi tabel USRAM/EEM di `0x114400` tidak bisa dibaca
  atau ditulis dari userspace.
- Tidak ada interface EEM/phyvolt. Jalur voltase big yang sebenarnya belum
  ditemukan, jadi 2.7 GHz big dan 3 GHz belum bisa diuji dengan aman.
- Belum ada pengujian runtime di A15/A16/A17/A24 4G: gate model sudah menerima
  kelimanya, tetapi angka clock, voltase, dan thermal-nya belum diukur.

## Temproot

HP uji memakai temproot: KernelSU dimuat sementara, bukan dari boot image yang
dipatch permanen. Full reboot melepas root sampai temproot dijalankan lagi, dan
`service.sh` memuat modul serta menerapkan profil setelah root kembali. Untuk
restart tanpa melepas root:

```sh
su -c "/data/adb/ksud soft-reboot"
```

Modul kernel tidak di-unload saat soft reboot, jadi OC yang aktif tetap aktif.

## Peringatan

- Modul ini di-force-load dengan CRC ditulis ulang. Kalau kernel berubah,
  `service.sh` mem-patch ulang CRC dan vermagic otomatis.
- `CPU_VOLT_WRITE_ENABLE` kini one-shot: modul menghapusnya sendiri setelah tiap apply, dan menu Advanced CPU LUT di WebUI sudah dihilangkan. Jangan set `CPU_VOLT_WRITE_ENABLE=1` secara manual sebagai mode permanen. Itu pernah merusak LUT row 0 sampai
  perlu power-off penuh.
- `CPU_VOLT_AUTO=1` (default) tetap menulis field voltase LUT (bit 28:12) satu
  kali per step 100 MHz. Field itu ditandai *unverified* di source; untuk profil
  stock+100 MHz risikonya kecil, tetapi set `CPU_VOLT_AUTO=0` kalau ingin
  frequency-only.
- Kalau bootloop, modul berhenti mencoba setelah dua attempt. Buat file
  `disable` di folder modul lewat adb/KernelSU, atau hapus modulnya.

## Fix: frequency lock / cluster stuck on 1.9 / 2.1 GHz (rev 2)

Gejala: setelah OC, kernel manager tidak bisa lock freq, cluster jatuh ke baris
stock kedua (little 1.9 GHz, big 2.1 GHz). Source UltraLemon tidak begitu.

Penyebab yang ditemukan dari perbandingan kode (BELUM diuji di perangkat):

1. **policy->max dipaksa.** Modul menulis `policy->max` langsung, padahal cpufreq
   menghitung ulang min/max dari QoS request tiap ada refresh (tulis
   scaling_min/max_freq, thermal, boost). Request yang masih di batas stock lama
   (2.0/2.2 GHz) menjepit policy kembali ke stock -> baris 1.9/2.1. Guardian lalu
   "mengejar" dengan menimpa `policy->max` tiap 250 ms, sehingga lock user dan
   thermal ikut ditimpa. Sekarang: request QoS yang masih tepat di batas lama
   dipindah ke batas OC (`oc_qos_follow`), request lain tidak disentuh, dan
   guardian hanya memperbaiki ceiling OC (tabel/cpuinfo). Mode lama:
   `cpu_guard_force_max=1` (otomatis aktif bila `freq_qos_update_request` tidak
   ketemu lewat kallsyms; dipanggil lewat pointer, jadi tidak menambah CRC).
2. **Tulis voltase LUT default aktif** (`CPU_VOLT_AUTO=1`). Source UltraLemon
   hanya menulis bit frekuensi. Field bit 28:12 tidak pernah dipakai driver
   Samsung dan pernah merusak LUT row 0. Default sekarang `CPU_VOLT_AUTO=0`, dan
   clock dibatasi 2.1/2.3 GHz selama voltase tidak ditulis. Mode lama masih ada.
3. **Konstanta A07 di model lain.** `CPU_BIG_STOCK_VOLT_RAW=77500` dan clock awal
   2000000/2200000 diganti: big memakai voltase stock yang ditangkap modul
   (`cpu_volt_pin_nonlittle`), clock awal dibaca dari CPU representatif.
4. `policy->max` user yang lebih rendah dari batas atas tidak lagi ditimpa saat apply.

Cara verifikasi (read-only):

```sh
P=/sys/module/overclock_mt6789/parameters
cat $P/cpu_limits   # qos_max_agg < clock OC = ada pembatas lain; lut0 != table0 = firmware menulis ulang LUT
cat $P/oc_status    # qos=1 artinya mode QoS aktif
```

Kalau cluster tetap turun ke 1.9/2.1 padahal `qos_max_agg` >= clock OC dan
`lut0 == table0`, batasnya ada di firmware (MCUPM/EEM) dan tidak bisa diperbaiki
dari modul ini. Kirim output `cpu_limits` + `dmesg | grep oc_mt6789`.


## Catatan v1.2.0 (audit)

- Tabel EM CPU hanya diubah field frequency-nya (perf/cost tidak), dan dipulihkan lewat Restore (target 0). Tidak dipulihkan saat unload modul. Efek ke scheduler/EAS belum diukur.
- Urutan lock: `oc_lock` -> `policy->rwsem`. Worker PLL GPU dan handler kretprobe tidak boleh mengambil `oc_lock` (dipakai `cancel_delayed_work_sync` di bawah lock).
- Identitas cluster dibuktikan dengan ukuran policy (6+2 di MT6789) selain urutan CPU; kalau urutannya terbalik, CPU Apply ditolak.
- Jalur `cpu_policy_targets_khz` (multi-policy dinamis) tidak punya module_param, jadi tidak terjangkau. Di MT6789 (2 policy) tidak berpengaruh.
- Audit statis saja. Belum ada build ulang kernel module, uji runtime, atau stress test di perangkat.
