-- Read-only reconciliation for birthday reservations BEFORE migration 20261028_0056.
--
-- The migration derives each active reservation's interval from its catalog slot in Asia/Almaty time and then forbids
-- overlaps per room. Run this first. Every row it returns is a pair of active bookings that would conflict. Resolve each
-- pair manually (release or move one booking, keeping the audit trail); do not edit rows silently.
--
-- Usage (read-only; never run an UPDATE from here):
--   psql "$DATABASE_URL" -f backend/scripts/reconcile_birthday_overlaps.sql
--
-- Free-time rows created by this release do not exist before the migration, so the query covers slot-based rows only.

WITH intervals AS (
    SELECT
        r.id,
        r.branch_id,
        r.room_id,
        r.kind,
        r.birthday_request_id,
        r.booking_date,
        (r.booking_date + s.starts_at) AT TIME ZONE 'Asia/Almaty' AS starts_at,
        (
            CASE WHEN s.ends_at > s.starts_at THEN r.booking_date ELSE r.booking_date + 1 END
            + s.ends_at
        ) AT TIME ZONE 'Asia/Almaty' AS ends_at,
        r.created_at
    FROM birthday_slot_reservations AS r
    JOIN birthday_booking_slots AS s ON s.id = r.slot_id
    WHERE r.released_at IS NULL
)
SELECT
    a.room_id,
    a.booking_date,
    a.id AS reservation_a,
    a.kind AS kind_a,
    a.birthday_request_id AS request_a,
    a.starts_at AS starts_a,
    a.ends_at AS ends_a,
    b.id AS reservation_b,
    b.kind AS kind_b,
    b.birthday_request_id AS request_b,
    b.starts_at AS starts_b,
    b.ends_at AS ends_b
FROM intervals AS a
JOIN intervals AS b
  ON a.room_id = b.room_id
 AND a.id < b.id
 AND tstzrange(a.starts_at, a.ends_at, '[)') && tstzrange(b.starts_at, b.ends_at, '[)')
ORDER BY a.room_id, a.starts_at;
