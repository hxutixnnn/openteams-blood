"""One transition per reducer branch. Strings and records are opaque equality IDs.

No claim about server behavior, native storage, parsing arbitrary JSON or liveness.
The synthetic Blood replays in sync.inc and delivery.inc exercise these branches.
"""

from proofs import prove
from z3 import (
    And,
    Array,
    ArraySort,
    Bool,
    Bools,
    BoolSort,
    If,
    Implies,
    Ints,
    IntSort,
    Not,
    Or,
    Store,
)


def prove_all():
    # S1 (#15) main.SendMessage, channels.begin, main.ChannelTick CreatePost.
    # A nonzero draft denotes nonempty text. Check any room at completion.
    room, target, draft, submitted = Ints("room target draft submitted")
    busy, started, ok = Bools("busy started ok")
    accepted = And(Not(busy), started)
    clear = And(accepted, ok, room == target, draft == submitted)

    def draft_safety(after):
        return And(
            Implies(Or(busy, Not(started), Not(ok)), after == draft),
            Implies(Or(room != target, draft != submitted), after == draft),
            Implies(clear, after == 0),
        )

    prove(
        "S1 channel post consumes only its confirmed draft",
        submitted != 0,
        draft_safety(If(clear, 0, draft)),
        draft_safety(If(room == target, 0, draft)),
    )

    # S2 (#21-23) main.hydrate_cache, merge_rooms and merge_channel_rooms.
    # Track one valid Graph key ch|team|channel, distinct from all chat keys.
    # Its snapshot has a row, and the channel refresh lists it at least once.
    # A room payload represents the joint (local ID, draft, pin, mute) tuple.
    cached, fresh = Ints("cached fresh")
    graph_first = Bool("graph_first")

    def both_orders(is_graph):
        # Direct-chat refresh retains Graph records and drops other old keys.
        retained_before_graph = If(Or(graph_first, is_graph), 1, 0)
        # Graph refresh emits one row per distinct key, then retains non-Graph rows.
        retained_direct = If(is_graph, 0, retained_before_graph)
        result_count = 1 + retained_direct
        payload = If(retained_before_graph == 1, cached, fresh)
        return And(result_count == 1, payload == cached)

    prove(
        "S2 both cache refresh orders preserve identity and preferences",
        cached != fresh,
        both_orders(True),
        both_orders(False),
    )
    # S3 arbitrary matching index in the old vector. The first match is
    # unique by precondition. All attributes must come from the same row.
    index, size, attr = Ints("index size attr")
    records = Array("records", IntSort(), ArraySort(IntSort(), IntSort()))
    old_row = records[index]
    transferred = records[size]
    for column in range(4):
        transferred = Store(transferred, column, old_row[column])
    prove(
        "S3 matching channel transfers ID, draft, mute and pin together",
        And(index >= 0, index < size, attr >= 0, attr < 4),
        transferred[attr] == old_row[attr],
        Store(transferred, 3, 0)[attr] == old_row[attr],
    )

    # S4 (#24-25) teams.checked_chats, checked_messages, TeamsSync.poll.
    # One accepted HTTP response. Input predicates describe cursor outcomes.
    array, parsed, ids = Bools("array parsed ids")
    old, new = Ints("old new")
    complete = And(array, parsed, ids)

    def page(install):
        result = If(install, new, old)
        return And(
            Implies(Not(complete), result == old),
            Implies(complete, result == new),
        )

    prove(
        "S4 a missing or invalid page cannot replace prior state",
        old != new,
        page(complete),
        page(True),
    )

    # S5 (#29) main.RealtimeTick, one workspace between resets. Integer keys
    # represent the injective length-prefixed (room,msg_id) encoding.
    seen = Array("seen", IntSort(), BoolSort())
    key, other, unread = Ints("key other unread")
    selected = Bool("selected")
    limit = 2**64 - 1
    first = Store(seen, key, True)
    second = Store(first, other, True)

    def count(history, n):
        return If(Or(history[key], selected, n == limit), n, n + 1)

    updated = count(seen, unread)
    prove(
        "S5 replay stays idempotent across another seen-key insertion",
        And(unread >= 0, unread <= limit),
        And(count(second, updated) == updated, updated >= unread, updated <= limit),
        count(seen, updated) == updated,
    )

    # S6 (#30) main.RealtimeTick Incoming, merge_rooms, ReadReceipt.
    stamp, previous, poll, horizon = Ints("stamp previous poll horizon")
    arrival = If(stamp >= previous, stamp, previous)
    current = If(arrival > poll, arrival, poll)
    prove(
        "S6 an older own receipt cannot consume newer realtime arrivals",
        And(stamp > 0, previous >= 0, poll >= 0, horizon >= 0, horizon < stamp),
        And(current >= previous, current >= stamp, Not(horizon >= current)),
        Not(horizon >= previous),
    )

    # S7 (#31) explicit main.MarkRead with a remote horizon, TeamsSync.poll,
    # main.SyncTick. No simultaneous change to the room's unread count.
    code, sent = Ints("code sent")
    transport = Bool("transport")
    success = And(transport, code >= 200, code < 300)
    confirm = And(accepted, success, room == target, current <= sent)

    def receipt(value):
        return And(
            Implies(Or(busy, Not(started), Not(success)), value == unread),
            Implies(Or(room != target, current > sent), value == unread),
            Implies(confirm, value == 0),
        )

    prove(
        "S7 explicit remote read needs success and a covering horizon",
        And(unread > 0, unread <= limit),
        receipt(If(confirm, 0, unread)),
        receipt(0),
    )

    # S8 (#32-34) presence.Operation and people.Operation, one setter poll
    # without reauthentication. The actual accepted field is slot 0, 1 or 2.
    op, field, change, stale = Ints("op field change stale")

    def field_safety(value):
        return And(
            Implies(And(accepted, ok, op == field), value == change),
            Implies(Or(op != field, Not(accepted), Not(ok)), value == old),
        )

    prove(
        "S8 acknowledgements update exactly the accepted profile field",
        And(op >= 0, op <= 2, field >= 0, field <= 2),
        field_safety(If(And(accepted, ok, op == field), change, old)),
        field_safety(If(op == 2, change, stale)),
    )

    # S9 (#35) auth.sign_out and keychain_clear_with. The native return
    # code is the only evidence of deletion, not a proof of disk contents.
    live = Bool("live")
    confirmed, signed_out, failed = 0, 1, 2
    detail = If(Not(live), signed_out, If(code == 0, confirmed, failed))
    prove(
        "S9 removal confirmation requires a successful live deletion",
        True,
        (detail == confirmed) == And(live, code == 0),
        (detail != signed_out) == And(live, code == 0),
    )


if __name__ == "__main__":
    prove_all()
