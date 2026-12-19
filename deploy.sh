#!/usr/bin/env bash
# Déploie le site vers l'hébergement OVH en SFTP (nécessite lftp).
#   ./deploy.sh       montre les changements, demande confirmation, envoie
#   ./deploy.sh -n    montre les changements, n'envoie rien
set -euo pipefail

# --- À adapter --------------------------------------------------------------
HOST="${DEPLOY_HOST:-ftp.cluster0XX.hosting.ovh.net}"   # le serveur utilisé avec sftp
PORT="${DEPLOY_PORT:-22}"
LOGIN="${DEPLOY_LOGIN:-cogipfy}"
REMOTE_DIR="${DEPLOY_DIR:-www}"
URL="${DEPLOY_URL:-https://cogip35.fr/}"
# ----------------------------------------------------------------------------

# Le site est le dossier qui contient ce script.
cd "$(dirname "${BASH_SOURCE[0]}")"

die() { echo "Erreur : $*" >&2; exit 1; }

dry_run=0
case "${1:-}" in
  "") ;;
  -n|--dry-run) dry_run=1 ;;
  *) die "option inconnue : $1 (seule -n est acceptée)" ;;
esac

command -v lftp >/dev/null || die "lftp manque : sudo apt install lftp"
[[ $HOST != *XX* ]] || die "renseigne HOST en haut du script"
[[ -s index.html ]] || die "pas d'index.html dans $PWD, déploiement annulé"

# Demandé une seule fois, jamais écrit sur disque ni visible dans ps.
if [[ -z ${LFTP_PASSWORD:-} ]]; then
  read -rsp "Mot de passe SFTP de $LOGIN : " LFTP_PASSWORD
  echo
fi
export LFTP_PASSWORD

# Vérifie la connexion et le dossier distant avant toute chose.
LC_ALL=C lftp -c "
  set cmd:fail-exit yes
  set net:max-retries 2
  set net:timeout 20
  open --env-password --user '$LOGIN' -p $PORT sftp://$HOST
  ls '$REMOTE_DIR/'
" >/dev/null || die "connexion impossible (mot de passe, HOST, PORT ?) ou dossier '$REMOTE_DIR' absent"

# Les fichiers exclus ne sont ni envoyés, ni supprimés du serveur.
sync_site() {
  LC_ALL=C lftp -c "
    set cmd:fail-exit yes
    set net:max-retries 2
    set net:timeout 20
    open --env-password --user '$LOGIN' -p $PORT sftp://$HOST
    mirror --reverse --delete --no-perms --verbose $* \
      --exclude-glob .git/ --exclude-glob .gitignore \
      --exclude-glob .well-known/ --exclude-glob .ovhconfig \
      --exclude-glob .env* --exclude-glob .vscode/ \
      --exclude-glob deploy.sh --exclude-glob README* \
      --exclude-glob *~ --exclude-glob *.swp \
      ./ '$REMOTE_DIR/'
  "
}

echo "Changements prévus ($PWD -> $LOGIN@$HOST:$REMOTE_DIR) :"
plan="$(sync_site --dry-run)"
# Ne garde que les lignes lisibles ; un fichier remplacé apparaît comme « Removing old » puis « Transferring », on masque le premier.
changes="$(awk '
  /^Transferring file / { sent[$0] = 1 }
  /^(Transferring|Removing|Making)/ { lines[++n] = $0 }
  END {
    for (i = 1; i <= n; i++) {
      l = lines[i]
      if (l ~ /^Removing old file /) { t = l; sub(/^Removing old file /, "Transferring file ", t); if (t in sent) continue }
      print l
    }
  }' <<<"$plan")"
if [[ -z $changes ]]; then
  echo "Rien à faire, le site est à jour."
  exit 0
fi
printf '%s\n' "$changes"
(( dry_run )) && exit 0

read -rp "Déployer ? [o/N] " answer
[[ $answer == [oOyY]* ]] || { echo "Annulé."; exit 0; }

sync_site

# Vérifie que la page en ligne est bien celle du dossier local.
if command -v curl >/dev/null; then
  if curl -fsSL --max-time 20 "$URL?deploy=$(date +%s)" | cmp -s - index.html; then
    echo "OK : $URL sert la nouvelle version."
  else
    echo "Envoyé, mais $URL ne renvoie pas exactement ton index.html (cache ?). À vérifier." >&2
  fi
fi
