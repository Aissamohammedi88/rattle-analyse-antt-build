#!/usr/bin/env bash
# Rattle/AnTT : coherence bas niveau deterministe, avec les propres outils des auteurs (antt/devloop.sh)
# Ne compile rien, ne modifie rien. Usage : bash coherence-bas-niveau.sh [dossier rattle-main]
set -u; export LC_ALL=C.UTF-8 PYTHONHASHSEED=0 PYTHONDONTWRITEBYTECODE=1
S=${1:-$HOME/rattle-analyse/src/rattle-main}
[ -d "$S/antt" ] || { echo "ECHEC : $S/antt introuvable (lance d'abord analyse-rattle.sh)"; exit 1; }
O=$HOME/rattle-analyse/bas-niveau; mkdir -p "$O"; R=$O/rapport.txt; : > "$O/resultats.tsv"
ok=0; ko=0
chk() { # nom, commande (lancee depuis antt/)
  local n=$1; shift
  if (cd "$S/antt" && "$@") > "$O/$n.log" 2>&1; then r=OK; ok=$((ok+1)); else r=ECHEC; ko=$((ko+1)); fi
  printf '  %-6s %s\n' "$r" "$n"; printf '%s\t%s\n' "$n" "$r" >> "$O/resultats.tsv"
}
{
echo "COHERENCE BAS NIVEAU - $S"
echo
echo "=== A. Controles statiques officiels d'AnTT (repris de antt/devloop.sh, sans build) ==="
chk debug-only-places    python3 tools/debug-only-places/places.py --check
chk codes-page           python3 tools/codes-page/codes.py --check
chk words-grammaire      python3 tools/words/words.py --check
chk statement-faults     python3 tools/statement-faults/run.py --self-test
chk match-faults         python3 tools/match-faults/run.py --self-test
olp() { O2=(); for it in */; do [[ $it == mathlib/ || $it == target/ ]] || O2+=("$it"); done
  python3 tools/own-library-paths/own_library_paths.py --check --beside port/cubical cubical port/cubical/overrides "${O2[@]}"; }
chk own-library-paths    olp
chk carry-nat            python3 tools/carry-nat/carry_nat.py --check
chk carry-text           python3 tools/carry-text/carry_text.py --check
chk invisible-characters python3 tools/invisible-characters/invisible_characters.py --check
echo
echo "=== B. Controles bas niveau ecrits ici ==="
# B1 modules orphelins : un .rs que aucun 'mod' ne declare n'est jamais compile (meme regle que devloop.sh)
orph() { cd "$S/antt"; f=0
  while IFS= read -r -d '' x; do b=$(basename "$x" .rs); d=$(dirname "$x")
    case "$b" in lib|main|mod) continue;; esac
    [ "$(basename "$d")" = bin ] && continue
    grep -qsE "^[[:space:]]*(pub(\([^)]*\))?[[:space:]]+)?mod[[:space:]]+${b}[[:space:]]*;|include!\\(\"([a-z_]+/)?${b}\\.rs\"\\)" \
      "$d/lib.rs" "$d/main.rs" "$d/mod.rs" "$d.rs" $(sed -nE "s|^#\[path = \"([a-z_]+\.rs)\"\]$|$d/\1|p" "$d/lib.rs" 2>/dev/null) \
      || { echo "ORPHELIN: $x"; f=1; }
  done < <(find crates kernels -path '*/src/*' -name '*.rs' -print0 | sort -z); return $f; }
chk modules-orphelins orph
# B2 liens symboliques casses (le zip GitHub contient 1281 liens)
sym() { cd "$S"; n=$(find . -xtype l | sort | tee /dev/stderr | wc -l); echo "liens: $(find . -type l | wc -l), casses: $n"; [ "$n" -eq 0 ]; }
chk liens-symboliques sym
# B3 la promesse de Cargo.toml : chaque crate interdit unsafe sauf 6 nommees
fbd() { cd "$S/antt"; n=0
  for r in $(find crates kernels tools -path '*/src/lib.rs' -o -path '*/src/main.rs' | sort); do
    grep -q '^#!\[forbid(unsafe_code)\]$' "$r" || { echo "sans forbid: $r"; n=$((n+1)); }; done
  echo "racines sans #![forbid(unsafe_code)] : $n (Cargo.toml en annonce 6 crates)"; }
chk forbid-unsafe fbd
# B4 en-tetes de licence : chaque source doit porter SPDX Apache-2.0
spdx() { cd "$S"; find antt/crates antt/kernels rattle/compiler -type f \( -name '*.rs' -o -name '*.rt' \) -print0 | sort -z \
  | xargs -0 grep -L 'SPDX-License-Identifier' | grep -v '/third_party/' | tee /tmp/spdx.$$ ; n=$(wc -l < /tmp/spdx.$$); rm -f /tmp/spdx.$$; echo "sans SPDX (hors third_party, code porte sous autre licence) : $n"; [ "$n" -eq 0 ]; }
chk entetes-licence spdx
# B5 Cargo.lock coherent avec Cargo.toml (lecture seule, sans reseau si deja telecharge)
lock() { cd "$S/antt"; command -v cargo >/dev/null || { echo "cargo absent"; return 1; }; cargo metadata --locked --format-version 1 > /dev/null; }
chk cargo-lock lock
echo
echo "=== Bilan : $ok OK, $ko ECHEC ==="
grep -h -E 'racines sans|liens:|sans SPDX' "$O"/forbid-unsafe.log "$O"/liens-symboliques.log "$O"/entetes-licence.log | sed 's/^/  /'
echo "  Detail de chaque controle : $O/<nom>.log"
echo "  empreinte : $(sort "$O/resultats.tsv" | sha256sum | cut -c1-16)"
} | tee "$R"
