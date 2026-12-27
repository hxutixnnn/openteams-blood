"""Delivery proof obligations per transition on a single account snapshot.

Nonzero integer keys denote stable identifiers. Local IDs are unique within
a room, remote IDs within a conversation. Checks do not model the server.
"""

from proofs import prove
from z3 import And, Array, Bool, If, Implies, Ints, IntSort, Not, Or, Store


def prove_all():
    # main.current_message, CommitEdit and UndoDeleteMsg. A scanned row may
    # occupy any slot. A missing target cannot authorize a different row.
    owner, chat, target, row, saved_slot, slot = Ints(
        "owner chat target row saved_slot slot"
    )
    keys = And(owner > 0, chat > 0, target > 0, row >= 0, saved_slot >= 0, slot >= 0)
    # Bound the scan to four rows, including holes (ID zero).
    rooms = Array("rooms", IntSort(), IntSort())
    new_body, old_body = Ints("new_body old_body")
    selected = -1
    for i in reversed(range(4)):
        selected = If(And(chat == owner, rooms[i] == target), i, selected)

    def scoped_write(choice):
        present = And(owner == chat, Or(*[rooms[i] == target for i in range(4)]))
        after = If(choice == slot, new_body, old_body)
        return And(
            (choice >= 0) == present,
            Implies(Or(rooms[slot] != target, owner != chat), after == old_body),
            Implies(present, rooms[choice] == target),
        )

    prove(
        "D03/04 edit and undo address exactly the saved pair",
        And(keys, slot < 4, saved_slot < 4),
        scoped_write(selected),
        scoped_write(saved_slot),
    )

    # messaging.WriteQueue.retry_failed_for_msg. Pointwise invariant over
    # each job. Only the selected room's failed job(s) for that local ID reset.
    failed = Bool("failed")
    reset = And(chat == owner, slot == saved_slot, failed)

    def isolated(change):
        after = If(change, False, failed)
        return And(
            Implies(Or(chat != owner, slot != saved_slot), after == failed),
            Implies(And(chat == owner, slot == saved_slot), Not(after)),
        )

    prove(
        "D05 retry isolation",
        keys,
        isolated(reset),
        isolated(And(slot == saved_slot, failed)),
    )

    # main.can_modify and SendThreadReply. No edit, reaction, deletion or
    # reply for a parent with no service ID. Blocked replies keep the draft.
    deleted, busy = Bool("deleted"), Bool("busy")
    draft, jobs = Ints("draft jobs")
    eligible = And(row != 0, Not(deleted))
    admit = And(eligible, Not(busy))

    def pending(allow):
        return Implies(
            row == 0,
            And(
                Not(eligible),
                If(allow, jobs + 1, jobs) == jobs,
                If(allow, 0, draft) == draft,
            ),
        )

    prove(
        "D16 pending target refuses writes",
        And(keys, draft > 0, jobs >= 0),
        pending(admit),
        pending(Not(busy)),
    )

    # main.preserve_writes, one pending root. A matched row is replaced in
    # place, otherwise the optimistic row is appended. Other rows whose ID
    # conflicts are assigned fresh IDs beyond the maximum.
    length, found, local, fresh, old_id = Ints("length found local fresh old_id")
    rows = Array("rows", IntSort(), IntSort())
    pre = And(
        length >= 0,
        found >= -1,
        found < length,
        local > 0,
        old_id > 0,
        fresh > local,
        fresh > old_id,
    )
    dest = If(found < 0, length, found)
    after_size = If(found < 0, length + 1, length)
    survivor = If(old_id == local, fresh, old_id)
    # Model the write into the refreshed array, including the append case.
    prove(
        "D17 in-flight and failed root retained",
        pre,
        And(
            dest >= 0,
            dest < after_size,
            Store(rows, dest, local)[dest] == local,
            survivor != local,
        ),
        And(dest < length, rows[dest] == local),
    )

    # messaging.fail_write and WriteTick. An HTTP start failure returns one
    # failure outcome, which maps a still-present row from sending to failed.
    started = Bool("started")
    before = Array("delivery", IntSort(), IntSort())

    def startup(emitted):
        after = If(emitted, Store(before, saved_slot, 2), before)
        return And(
            after[saved_slot] == 2,
            Implies(slot != saved_slot, after[slot] == before[slot]),
        )

    prove(
        "D18 startup failure reaches matching row",
        And(keys, Not(started), before[saved_slot] == 1),
        startup(Not(started)),
        startup(False),
    )

    # messaging.prepare_undo. At most one outstanding Delete per target.
    # A busy delete blocks Undo. Otherwise remove it and shift any active
    # index after the removed job left by one, keeping the same active job.
    n, delete, active = Ints("n delete active")
    domain = And(n > 0, delete >= 0, delete < n, active >= -1, active < n)
    allowed = active != delete
    shifted = If(active > delete, active - 1, active)
    original = If(shifted >= delete, shifted + 1, shifted)

    # Universal check at any position in the compacted array, even on
    # cancellation while an unrelated HTTP request is active.
    def removed(size, source):
        return Implies(
            And(allowed, slot >= 0, slot < size),
            And(source >= 0, source < n, source != delete),
        )

    prove(
        "D19 undo excludes older delete retries",
        domain,
        And(
            Implies(allowed, And(shifted < n - 1, shifted >= -1, original == active)),
            removed(n - 1, If(slot >= delete, slot + 1, slot)),
        ),
        removed(n, slot),
    )

    # set_msg_delivery maps only local drafts of the same room and parent.
    # Positive integers denote remote keys, negative integers local keys.
    parent, pending_id = Ints("parent pending_id")
    same = And(owner == chat, parent == -pending_id)
    prove(
        "D20 draft migration preserves unrelated keys",
        And(keys, pending_id > 0, parent != 0),
        If(same, target, parent)
        == If(Or(owner != chat, parent != -pending_id), parent, target),
        If(parent == -pending_id, target, parent) == If(same, target, parent),
    )


if __name__ == "__main__":
    prove_all()
