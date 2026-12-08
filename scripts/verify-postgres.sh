#!/usr/bin/env bash
# Kiểm cụm CNPG cinema-pg: 3 bản, ≥1 bản phụ đồng bộ, role/quyền/schema đúng, đăng nhập bằng mật khẩu.
set -euo pipefail
kubectl() { command kubectl --context "${KUBE_CONTEXT:-k3d-cinema}" "$@"; }
NS=cinema
fail() { echo "FAIL: $*" >&2; exit 1; }
kubectl -n $NS wait cluster/cinema-pg --for=condition=Ready --timeout=300s >/dev/null
P=$(kubectl -n $NS get pod -l cnpg.io/cluster=cinema-pg,cnpg.io/instanceRole=primary -o jsonpath='{.items[0].metadata.name}')
sql() { kubectl -n $NS exec "$P" -c postgres -- psql -U postgres -d cinema -v ON_ERROR_STOP=1 -tAc "$1"; }

[ "$(sql "select count(*) from pg_stat_replication")" = 2 ] || fail "không đủ 2 bản phụ"
[ "$(sql "select count(*) from pg_stat_replication where sync_state in ('sync','quorum')")" -ge 1 ] || fail "không có bản phụ đồng bộ"

for r in core_app booking_app booking_jobs paymock_app; do
  [ "$(sql "select rolcanlogin from pg_roles where rolname = '$r'")" = t ] || fail "$r chưa LOGIN"
done
[ "$(sql "select string_agg(rolname, ',' order by rolname) from pg_roles where rolbypassrls and rolname not like 'postgres%' and rolname not like 'streaming%' and rolname not like 'cnpg%'")" = booking_jobs ] \
  || fail "chỉ booking_jobs được BYPASSRLS"

for s in core booking paymock; do
  [ "$(sql "select pg_get_userbyid(nspowner) from pg_namespace where nspname = '$s'")" = cinema_owner ] || fail "schema $s sai chủ"
done

# Quyền mặc định: bảng mới của cinema_owner trong booking ⇒ booking_jobs chỉ SELECT.
sql "set role cinema_owner; create table booking.verify_probe (id int); reset role;" >/dev/null
got=$(sql "select has_table_privilege('booking_jobs','booking.verify_probe','SELECT')::text || has_table_privilege('booking_jobs','booking.verify_probe','UPDATE')::text || has_table_privilege('booking_app','booking.verify_probe','UPDATE')::text")
sql "drop table booking.verify_probe" >/dev/null
[ "$got" = truefalsetrue ] || fail "quyền mặc định sai ($got)"

for pair in core_app:pg-core-app booking_app:pg-booking-app booking_jobs:pg-booking-jobs paymock_app:pg-paymock-app cinema_owner:pg-owner; do
  role=${pair%%:*}; secret=${pair#*:}
  pw=$(kubectl -n $NS get secret "$secret" -o jsonpath='{.data.password}' | base64 -d)
  kubectl -n $NS exec "$P" -c postgres -- env PGPASSWORD="$pw" psql -h localhost -U "$role" -d cinema -tAc 'select 1' >/dev/null \
    || fail "$role không đăng nhập được bằng mật khẩu"
done
echo PASS
