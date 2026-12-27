#!/usr/bin/env bash
# rotate-secrets.sh <env-file> <SECRET.KEY>… — sinh lại giá trị (openssl rand -hex 24), chỉ in tên khóa.
# Giá trị chỉ đi qua lệnh có sẵn của bash nên không lên dòng lệnh của tiến trình nào (ps).
set -euo pipefail
usage="dùng: rotate-secrets.sh <env-file> <SECRET.KEY>…"
file=${1:?$usage}; shift
[ $# -gt 0 ] || { echo "$usage" >&2; exit 1; }
[ -f "$file" ] || { echo "không có file $file" >&2; exit 1; }
keys=("$@"); vals=()
for k in "${keys[@]}"; do
  # Không in lại đối số có "=": người gõ có thể đã dán cả giá trị.
  case $k in *=*) echo "chỉ ghi tên khóa dạng SECRET.KEY, không kèm giá trị" >&2; exit 1 ;; esac
  found=0; file_ref=0
  while IFS= read -r line || [ -n "$line" ]; do
    case $line in "$k="*) found=1 ;; esac
    case $line in "$k=@"*) file_ref=1 ;; esac
  done < "$file"
  [ $found = 1 ] || { echo "không có khóa $k trong $file, chưa sửa gì" >&2; exit 1; }
  # Chỉ mật khẩu/token do mình tự đặt: ghi hex lên khóa khác là hỏng, và giá trị cũ mất.
  case $k in
    *.@type) why="là kiểu Secret, không phải mật khẩu" ;;
    r2-backup.*|*TUNNEL_TOKEN) why="do bên ngoài cấp (Cloudflare): tạo giá trị mới ở đó rồi tự dán vào file" ;;
    *password|*PASSWORD|cinema-internal.CINEMA_INTERNAL_TOKEN|booking-qr.CINEMA_TICKET_QR_SECRET|_k3s.K3S_TOKEN) why= ;;
    *) why="không phải mật khẩu hay token mình tự đặt" ;;
  esac
  [ $file_ref = 0 ] || why="có giá trị @… là đường dẫn file (khóa JWT: scripts/gen-jwt.sh)"
  [ -z "$why" ] || { echo "từ chối $k: $why; chưa sửa gì" >&2; exit 1; }
  v=$(openssl rand -hex 24)
  [ ${#v} = 48 ] || { echo "openssl không sinh được giá trị, chưa sửa gì" >&2; exit 1; }
  vals+=("$v")
done
umask 077
tmp=$(mktemp "$(dirname "$file")/.rotate.XXXXXX"); trap 'rm -f "$tmp"' EXIT
while :; do
  nl=1; IFS= read -r line || { nl=0; [ -n "$line" ] || break; }
  i=0
  for k in "${keys[@]}"; do
    case $line in "$k="*) line="$k=${vals[$i]}" ;; esac
    i=$((i + 1))
  done
  if [ $nl = 1 ]; then printf '%s\n' "$line"; else printf '%s' "$line"; break; fi
done < "$file" > "$tmp"
mv "$tmp" "$file"
for k in "${keys[@]}"; do echo "đã sinh lại $k"; done
