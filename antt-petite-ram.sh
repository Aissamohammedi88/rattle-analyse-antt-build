#!/usr/bin/env bash
# AnTT (le verificateur de preuves de Rattle) : compilation adaptee a une petite RAM (7-8 Gio)
# La doc demande 9 Gio : on reduit la memoire sans toucher au code (variables Cargo officielles).
# Usage : bash antt-petite-ram.sh [dossier rattle-main]
set -u
S=${1:-$HOME/rattle-analyse/src/rattle-main}; A=$S/antt
[ -f "$A/Cargo.toml" ] || { echo "ECHEC : $A introuvable"; exit 1; }
LOG=$HOME/rattle-analyse/antt-build.log; mkdir -p "$(dirname "$LOG")"
echo "=== 1. Machine ==="
RAM=$(awk '/MemTotal/{printf "%d",$2/1048576}' /proc/meminfo); SW=$(awk '/SwapTotal/{printf "%d",$2/1048576}' /proc/meminfo)
DISK=$(df -BG --output=avail "$A" | tail -1 | tr -dc 0-9)
echo "  RAM ${RAM} Gio, swap ${SW} Gio, disque libre ${DISK} Go"
[ "$DISK" -ge 6 ] || { echo "ECHEC : il faut ~6 Go libres (toolchain + target/). Libere de la place."; exit 1; }

echo "=== 2. Swap compresse en RAM (zram) si RAM+swap < 12 Gio ==="
if [ $((RAM+SW)) -lt 12 ]; then
  sudo apt-get install -y zram-tools >/dev/null && \
  printf 'ALGO=zstd\nPERCENT=100\nPRIORITY=100\n' | sudo tee /etc/default/zramswap >/dev/null && \
  sudo systemctl restart zramswap && echo "  zram actif :" && swapon --show | sed 's/^/   /'
else echo "  inutile"; fi

echo "=== 3. Toolchain epinglee par les auteurs (rust-toolchain.toml) ==="
command -v rustup >/dev/null || { echo "ECHEC : rustup absent (https://rustup.rs)"; exit 1; }
command -v cc >/dev/null || { echo "ECHEC : compilateur C absent (sudo apt install build-essential)"; exit 1; }
cd "$A" && rustup show active-toolchain || rustup toolchain install "$(sed -n 's/^channel *= *"\(.*\)"/\1/p' rust-toolchain.toml)" --profile minimal

echo "=== 4. Compilation economique en memoire ==="
# Le Cargo.toml impose lto="fat" + codegen-units=1 (le plus gourmand). On les remplace par variables
# d'environnement : le code compile est le meme, le binaire est un peu moins rapide.
export CARGO_BUILD_JOBS=${JOBS:-2} CARGO_PROFILE_RELEASE_LTO=false CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16 CARGO_PROFILE_RELEASE_DEBUG=0
unset RUSTFLAGS CARGO_ENCODED_RUSTFLAGS   # devloop.sh : ces variables effacent la config du projet
echo "  jobs=$CARGO_BUILD_JOBS lto=off codegen-units=16  (journal : $LOG)"
t0=$(date +%s)
( while sleep 5; do awk '/MemAvailable/{print $2}' /proc/meminfo; done ) > /tmp/antt-mem.$$ & MON=$!
cargo build --release --locked -p antt -p antt-core > "$LOG" 2>&1; rc=$?
kill $MON 2>/dev/null
MIN=$(sort -n /tmp/antt-mem.$$ | head -1); rm -f /tmp/antt-mem.$$
echo "  duree $(( ($(date +%s)-t0)/60 )) min, RAM libre minimale ${MIN:-?} Ko, code $rc"
if [ $rc -ne 0 ]; then
  tail -15 "$LOG"
  grep -qiE 'killed|signal: 9|out of memory|SIGKILL' "$LOG" && echo ">> Manque de memoire : relance avec JOBS=1 bash $0"
  exit 1
fi

echo "=== 5. Le binaire fonctionne-t-il ? ==="
B=$A/target/release
ls -l "$B/antt" "$B/antt-core" | awk '{print "  "$5" octets  "$9}'
sha256sum "$B/antt" "$B/antt-core" | sed 's/^/  sha256 /'
"$B/antt" --help >/dev/null 2>&1 && echo "  OK antt repond" || echo "  ECHEC antt ne repond pas"
echo
echo "Utilisation (README d'AnTT) : cd $A/lib && $B/antt check src"
