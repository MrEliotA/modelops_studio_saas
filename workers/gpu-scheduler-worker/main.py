"""gpu-scheduler-worker

Standalone worker (no FastAPI). Runs a single scheduling loop that:
  1. Acquires a PostgreSQL advisory lock (single-leader across any number of
     replicas — only one instance is active at a time).
  2. Requeues jobs that were dispatched but never started (stale dispatch guard).
  3. For each GPU pool / isolation class, picks the next eligible job using a
     single JOIN query (replaces the previous N+1 pattern) and dispatches it
     via NATS.

Deploy with replicas=1. The advisory lock makes it safe to run multiple replicas
for HA (only the lock-holder does work), but a single replica is sufficient.
"""

from __future__ import annotations

import asyncio
import json
import os
import uuid
from pathlib import Path

import asyncpg
import structlog
import nats

from mlops_common.nats_client import ensure_streams, publish

log = structlog.get_logger("gpu-scheduler-worker")

LOCK_KEY = 912345678  # Stable advisory lock key — must match across deploys.

DEFAULT_POLICY = {
    "plan": "free",
    "t4_max_concurrency": 1,
    "mig_max_concurrency": 0,
    "max_queued_jobs": 50,
    "priority_boost": 0,
}


# ── Slot configuration ────────────────────────────────────────────────────────

def _t4_shared_slots() -> int:
    return int(os.getenv("T4_SHARED_SLOTS", os.getenv("T4_TOTAL_SLOTS", "8")))

def _t4_exclusive_slots() -> int:
    return int(os.getenv("T4_EXCLUSIVE_SLOTS", "1"))

def _mig_slots() -> int:
    return int(os.getenv("MIG_TOTAL_SLOTS", "0"))


# ── Advisory lock ─────────────────────────────────────────────────────────────

async def _try_lock(conn: asyncpg.Connection) -> bool:
    return bool(await conn.fetchval("SELECT pg_try_advisory_lock($1)", LOCK_KEY))

async def _unlock(conn: asyncpg.Connection) -> None:
    await conn.execute("SELECT pg_advisory_unlock($1)", LOCK_KEY)


# ── Stale dispatch guard ──────────────────────────────────────────────────────

async def _requeue_stale_dispatched(pool: asyncpg.Pool) -> None:
    timeout_s = float(os.getenv("DISPATCH_TIMEOUT_SECONDS", "120"))
    async with pool.acquire() as conn:
        n = await conn.fetchval(
            """
            WITH stale AS (
                UPDATE gpu_jobs
                SET status='QUEUED',
                    gpu_pool_assigned=NULL,
                    dispatch_token=NULL,
                    dispatched_at=NULL,
                    updated_at=now()
                WHERE status='DISPATCHED'
                  AND dispatched_at < (now() - ($1::float * interval '1 second'))
                RETURNING 1
            )
            SELECT COUNT(1) FROM stale
            """,
            timeout_s,
        )
    if n:
        log.info("requeued_stale_dispatched", count=int(n))


# ── Single-query job selection (replaces N+1 pattern) ────────────────────────

async def _select_next_job(
    pool: asyncpg.Pool,
    pool_name: str,
    isolation: str,
    inflight_by_tenant: dict[str, int],
) -> tuple[str, str] | None:
    """Return (tenant_id, job_id) for the highest-priority dispatchable job.

    Single SQL round-trip: JOINs gpu_jobs with tenant_gpu_policies so we can
    apply per-tenant concurrency limits and priority boosts without N+1 queries.
    """
    async with pool.acquire() as conn:
        rows = await conn.fetch(
            """
            SELECT j.tenant_id::text AS tenant_id,
                   j.id::text        AS job_id,
                   p.t4_max_concurrency,
                   p.mig_max_concurrency,
                   p.priority_boost
            FROM   gpu_jobs j
            LEFT JOIN tenant_gpu_policies p ON p.tenant_id = j.tenant_id
            WHERE  j.status = 'QUEUED'
              AND  (j.gpu_pool_requested = $1 OR j.gpu_pool_requested = 'auto')
              AND  (j.isolation_level    = $2
                    OR (j.isolation_level = 'isolated' AND $2 = 'exclusive'))
            ORDER BY (j.priority + COALESCE(p.priority_boost, 0)) DESC,
                     j.requested_at ASC
            """,
            pool_name,
            isolation,
        )

    for row in rows:
        tid = row["tenant_id"]
        pb = int(row["priority_boost"] or 0)
        max_c = (
            int(row["t4_max_concurrency"] or DEFAULT_POLICY["t4_max_concurrency"])
            if pool_name == "t4"
            else int(row["mig_max_concurrency"] or DEFAULT_POLICY["mig_max_concurrency"])
        )
        if inflight_by_tenant.get(tid, 0) < max_c:
            return tid, row["job_id"]

    return None


async def _inflight_counts(
    pool: asyncpg.Pool, pool_name: str, isolation: str | None = None
) -> dict[str, int]:
    async with pool.acquire() as conn:
        if isolation:
            rows = await conn.fetch(
                """
                SELECT tenant_id::text AS tenant_id, COUNT(1) AS cnt
                FROM   gpu_jobs
                WHERE  status IN ('RUNNING','DISPATCHED')
                  AND  gpu_pool_assigned = $1
                  AND  (isolation_level = $2 OR (isolation_level = 'isolated' AND $2 = 'exclusive'))
                GROUP BY tenant_id
                """,
                pool_name, isolation,
            )
        else:
            rows = await conn.fetch(
                """
                SELECT tenant_id::text AS tenant_id, COUNT(1) AS cnt
                FROM   gpu_jobs
                WHERE  status IN ('RUNNING','DISPATCHED')
                  AND  gpu_pool_assigned = $1
                GROUP BY tenant_id
                """,
                pool_name,
            )
    return {r["tenant_id"]: int(r["cnt"]) for r in rows}


async def _inflight_total(
    pool: asyncpg.Pool, pool_name: str, isolation: str | None = None
) -> int:
    async with pool.acquire() as conn:
        if isolation:
            v = await conn.fetchval(
                """
                SELECT COUNT(1) FROM gpu_jobs
                WHERE  status IN ('RUNNING','DISPATCHED')
                  AND  gpu_pool_assigned = $1
                  AND  (isolation_level = $2 OR (isolation_level = 'isolated' AND $2 = 'exclusive'))
                """,
                pool_name, isolation,
            )
        else:
            v = await conn.fetchval(
                "SELECT COUNT(1) FROM gpu_jobs WHERE status IN ('RUNNING','DISPATCHED') AND gpu_pool_assigned=$1",
                pool_name,
            )
    return int(v or 0)


# ── Dispatch ──────────────────────────────────────────────────────────────────

async def _dispatch_job(
    pool: asyncpg.Pool,
    js,
    job_id: str,
    pool_name: str,
    dispatch_subject: str,
) -> bool:
    token = str(uuid.uuid4())

    async with pool.acquire() as conn:
        row = await conn.fetchrow(
            """
            UPDATE gpu_jobs
            SET status='DISPATCHED',
                gpu_pool_assigned=$2,
                dispatch_token=$3::uuid,
                dispatch_attempts=dispatch_attempts+1,
                dispatched_at=now(),
                updated_at=now()
            WHERE id=$1::uuid AND status='QUEUED'
            RETURNING id::text AS id
            """,
            job_id, pool_name, token,
        )
        if not row:
            return False  # lost race — another instance dispatched it

    try:
        await publish(js, dispatch_subject, {"job_id": job_id, "dispatch_token": token})
        return True
    except Exception as e:
        log.warning("dispatch_publish_failed", job_id=job_id, error=str(e))
        # Roll back to QUEUED so the next tick can retry.
        async with pool.acquire() as conn:
            await conn.execute(
                """
                UPDATE gpu_jobs
                SET status='QUEUED',
                    gpu_pool_assigned=NULL,
                    dispatch_token=NULL,
                    dispatched_at=NULL,
                    updated_at=now()
                WHERE id=$1::uuid AND status='DISPATCHED' AND dispatch_token=$2::uuid
                """,
                job_id, token,
            )
        return False


# ── Per-pool scheduling ───────────────────────────────────────────────────────

async def _schedule_pool(
    pool: asyncpg.Pool,
    js,
    pool_name: str,
    isolation: str,
    slots: int,
    dispatch_subject: str,
    max_per_tick: int = 10,
) -> None:
    if slots <= 0:
        return

    inflight = await _inflight_total(pool, pool_name, isolation)
    capacity = max(0, slots - inflight)
    if capacity <= 0:
        return

    for _ in range(min(capacity, max_per_tick)):
        inflight_by_tenant = await _inflight_counts(pool, pool_name, isolation)
        result = await _select_next_job(pool, pool_name, isolation, inflight_by_tenant)
        if result is None:
            return
        _, job_id = result
        ok = await _dispatch_job(pool, js, job_id, pool_name, dispatch_subject)
        if not ok:
            return


async def _schedule_t4(pool: asyncpg.Pool, js) -> None:
    shared_slots = _t4_shared_slots()
    exclusive_slots = _t4_exclusive_slots()

    inflight_excl = await _inflight_total(pool, "t4", "exclusive")

    # If exclusive jobs are in flight, only dispatch more exclusive until clear.
    if inflight_excl > 0:
        await _schedule_pool(pool, js, "t4", "exclusive", exclusive_slots,
                             "mlops.gpu.jobs.dispatched.t4.exclusive")
        return

    inflight_shared = await _inflight_total(pool, "t4", "shared")
    # If shared jobs are in flight, only dispatch more shared.
    if inflight_shared > 0:
        await _schedule_pool(pool, js, "t4", "shared", shared_slots,
                             "mlops.gpu.jobs.dispatched.t4.shared")
        return

    # Idle cluster: prefer exclusive if any queued; otherwise shared.
    async with pool.acquire() as conn:
        has_excl = await conn.fetchval(
            "SELECT 1 FROM gpu_jobs WHERE status='QUEUED' AND "
            "(gpu_pool_requested='t4' OR gpu_pool_requested='auto') AND "
            "(isolation_level='exclusive' OR isolation_level='isolated') LIMIT 1"
        )

    if has_excl:
        await _schedule_pool(pool, js, "t4", "exclusive", exclusive_slots,
                             "mlops.gpu.jobs.dispatched.t4.exclusive", max_per_tick=1)
    else:
        await _schedule_pool(pool, js, "t4", "shared", shared_slots,
                             "mlops.gpu.jobs.dispatched.t4.shared")


async def _schedule_mig(pool: asyncpg.Pool, js) -> None:
    await _schedule_pool(pool, js, "mig", "shared", _mig_slots(),
                         "mlops.gpu.jobs.dispatched.mig")


# ── Heartbeat (for liveness probe) ───────────────────────────────────────────

def _write_heartbeat() -> None:
    Path("/tmp/scheduler-heartbeat").write_text(str(asyncio.get_event_loop().time()))

def _signal_ready() -> None:
    Path("/tmp/scheduler-ready").touch()
    log.info("scheduler_ready")


# ── Main ──────────────────────────────────────────────────────────────────────

async def main() -> None:
    database_url = os.getenv("DATABASE_URL", "")
    nats_url = os.getenv("NATS_URL", "nats://nats:4222")
    tick = float(os.getenv("SCHEDULER_TICK_SECONDS", "0.5"))

    pool = await asyncpg.create_pool(database_url)
    nc = await nats.connect(
        nats_url,
        reconnect_time_wait=2,
        max_reconnect_attempts=-1,
    )
    js = nc.jetstream()
    await ensure_streams(js)

    _signal_ready()
    log.info("scheduler_loop_started", tick_seconds=tick)

    while True:
        try:
            async with pool.acquire() as conn:
                locked = await _try_lock(conn)
                if not locked:
                    await asyncio.sleep(tick)
                    continue
                try:
                    await _requeue_stale_dispatched(pool)
                    await _schedule_t4(pool, js)
                    await _schedule_mig(pool, js)
                    _write_heartbeat()
                finally:
                    await _unlock(conn)
        except Exception as e:
            log.exception("scheduler_loop_error", error=str(e))

        await asyncio.sleep(tick)


if __name__ == "__main__":
    asyncio.run(main())
