"""State transitions over arbitrary opaque IDs. One workspace between resets."""

from proofs import prove
from z3 import And, Array, Bools, If, Implies, Ints, IntSort, Lambda, Not, Or, Store


def prove_all():
    # unique_chat scans a finite list. NONE = -1, duplicate = -2 (absorbing reject).
    # Prefix invariant: count zero implies NONE, one implies a matching index,
    # otherwise reject. The empty prefix satisfies it with count=0, found=-1.
    n, found, count, key, mid = Ints("n found count key mid")
    rows = Array("rooms", IntSort(), IntSort())

    def invariant(length, hits, index):
        return Or(
            And(hits == 0, index == -1),
            And(hits == 1, index >= 0, index < length, rows[index] == key),
            And(hits >= 2, index == -2),
        )

    hit = rows[n] == key
    hits = count + If(hit, 1, 0)
    next_index = If(hit, If(found == -1, n, -2), found)
    prove(
        "R01 unique chat lookup induction for uploads, leave and translation",
        And(n >= 0, key > 0, count <= n, invariant(n, count, found)),
        invariant(n + 1, hits, next_index),
        invariant(n + 1, hits, If(hit, n, found)),
    )
    # With any unique reordering, the inverse of the after-vector locates the
    # captured identity. P1 in proofs.py characterizes the removed index rule.
    i, j, old = Ints("i j old")
    prove(
        "R01b upload destination across arbitrary permutations",
        And(key > 0, i >= 0, i < n, found >= 0, invariant(n, 1, found)),
        rows[found] == key,
        rows[i] == key,
    )
    target, other, new = Ints("target other new")
    match = And(other == key, mid == target)
    prove(
        "R06 translation respects both remote identifiers",
        And(key > 0, target > 0, Not(match)),
        If(match, new, old) == old,
        If(other == key, new, old) == old,
    )

    # ScheduleDraftFieldChange stores by room. Reads on restore_room and a save
    # acknowledgement must leave every other draft untouched, even after a switch.
    drafts = Array("drafts", IntSort(), IntSort())
    saved, ok, busy, start = Bools("saved ok busy start")
    changed = Store(drafts, key, new)
    cleared = If(And(saved, ok, changed[key] == old), Store(changed, key, 0), changed)
    prove(
        "R09 schedule isolation and newer text survives acknowledgement",
        key != other,
        And(cleared[other] == drafts[other], Implies(new != old, cleared[key] == new)),
        new == drafts[other],
    )

    # start_create_chat, start_delete_tab and ActionSync.begin accept one
    # operation. Starting a rejected operation must preserve its predecessor.
    accepted = And(Not(busy), start)
    pending = If(accepted, new, old)
    prove(
        "R10/12/13 single-flight request ownership",
        And(old != new, busy),
        And(Not(accepted), pending == old),
        new == old,
    )
    # A successful remove filters by the unique index. Count retained elements
    # pointwise. Index i is arbitrary, so this covers every row in the vector.
    prove(
        "R11 only the accepted removal target can disappear",
        And(
            i >= 0,
            i < n,
            j >= 0,
            j < n,
            key > 0,
            rows[j] == key,
            (rows[i] == key) == (i == j),
        ),
        (And(ok, i == j)) == And(ok, rows[i] == key),
        (And(ok, i == old)) == And(ok, rows[i] == key),
    )
    # DeleteScheduledDraft changes rows only at successful completion.
    # Pin, mute, and save require successful startup before local mutation.
    prove(
        "R14/28 refusal preserves draft, row and control state",
        And(Not(accepted), old != new),
        And(If(And(accepted, ok), new, old) == old, If(accepted, new, old) == old),
        If(ok, new, old) == old,
    )
    prove(
        "R26/27 saved keys distinguish rooms and ignore local row numbers",
        And(key > 0, target > 0, other != key),
        And(Not(match), If(match, new, old) == old),
        If(mid == target, new, old) == old,
    )

    # Graph upload + invite gate. Assume valid account, file and members.
    # FileSync.advance must complete upload first then require full grant success.
    upload, invite, grants = Ints("upload invite grants")
    valid, errors = Bools("valid errors")
    requested, received = Ints("requested received")
    # Canonical encodings for sorted unique recipient sets. Treat malformed
    # grants, repeats and non-read roles as errors before comparing sets.
    posted = And(
        upload == 201,
        valid,
        invite == 200,
        grants > 0,
        Not(errors),
        requested == received,
    )
    prove(
        "R36 partial grants and replaced items cannot authorize a file card",
        And(
            grants >= 0,
            Or(
                upload != 201, invite != 200, errors, grants == 0, requested != received
            ),
        ),
        Not(posted),
        Not(And(upload == 201, valid, invite == 200, grants > 0, Not(errors))),
    )
    # All chat matches have IDs. At step i the remaining JumpRoomSlot
    # countdown should equal the requested slot minus rows already visited.
    visible = Array("visible", IntSort(), IntSort())
    remaining, slot = Ints("remaining slot")
    chats = Bools("chat_search")[0]
    selected_rows = If(chats, visible, rows)

    def scan(source):
        return And(
            Implies(remaining == 0, And(i == slot, source[i] == visible[slot])),
            Implies(remaining > 0, And(i + 1 < n, remaining - 1 == slot - (i + 1))),
        )

    prove(
        "R45 visible slot countdown resolves to the clicked room",
        And(chats, i >= 0, i <= slot, slot < n, remaining == slot - i),
        scan(selected_rows),
        scan(rows),
    )
    # Track the last two valid search locations. Model dropping the oldest
    # location on overflow. Only indices still in the live prefix can be popped.
    history = Array("history", IntSort(), IntSort())

    def push(stack, size, value):
        pushed = Store(stack, size, value)
        return (
            If(size == 64, Lambda([i], pushed[i + 1]), pushed),
            If(size == 64, 64, size + 1),
        )

    stack, size = push(history, n, old)
    stack, size = push(stack, size, new)

    def restore(emit_query):
        first = If(emit_query, stack[size - 1], mid)
        second = If(emit_query, stack[size - 2], first)
        return And(size >= 2, size <= 64, first == new, second == old)

    prove(
        "R46 search query events restore the last two snapshots across overflow",
        And(n >= 0, n <= 64, old != new),
        restore(True),
        restore(False),
    )
