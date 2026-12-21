# Sandbox Rekaman Video NATA POS

Folder ini adalah **ruang ketik terisolasi** untuk skrip `autotyper.py` dan VS Code Snippets (`nata-p1-1` s.d. `nata-p7-3`).
Seluruh file `.dart` dan `.sql` di dalam folder ini diabaikan oleh Git (`.gitignore` lokal) sehingga kode produksi di `lib/` **100% aman**.

## Perintah Cepat

```powershell
# 1. Aktifkan tampilan bersih & anti double-bracket di VS Code
.\tools\video_autotyper\toggle_record_mode.ps1 -On

# 2. Siapkan file starter untuk Part tertentu (mis. Part 1)
python tools/video_autotyper/autotyper.py --prepare part1

# 3. Buka menu interaktif Part 1 (tinggal pilih 1, 2, atau 3)
python tools/video_autotyper/autotyper.py --part 1

# 4. Reset bersih bila ingin retake
python tools/video_autotyper/autotyper.py --reset

# 5. Kembalikan pengaturan VS Code normal setelah selesai rekam
.\tools\video_autotyper\toggle_record_mode.ps1 -Off
```
