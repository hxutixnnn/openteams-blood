"""Integer models of specific branches, with a satisfiable negative control for each."""

from z3 import (
    And,
    Array,
    If,
    Implies,
    Ints,
    IntSort,
    Not,
    Or,
    Solver,
    get_version_string,
    sat,
    unsat,
)


def prove(name, pre, claim, broken):
    for goal, expected in ((claim, unsat), (broken, sat)):
        s = Solver()
        s.set(timeout=5000)
        s.add(pre, Not(goal))
        status = s.check()
        if status != expected:
            raise ValueError(
                f"{name}: expected {expected}, got {status}, {s.model() if status == sat else s.reason_unknown()}"
            )
    print(f"PROVED {name} (negation unsatisfiable, control satisfiable)")


def prove_all():
    print("Z3", get_version_string())
    # main.merge_rooms and handle(MediaTick). Rename the original rooms by their old positions.
    n, i, j = Ints("n i j")
    after = Array("after", IntSort(), IntSort())
    index = Array("index", IntSort(), IntSort())
    bounds = And(n > 0, i >= 0, i < n, j >= 0, j < n)
    # after is the refreshed vector, index its inverse, j = index[old room i].
    # It suffices to instantiate inverse laws at i. No assumption about a fixed point.
    unique = And(index[after[i]] == i, after[index[i]] == i, j == index[i])
    prove(
        "P1 positional delivery agrees exactly at fixed points",
        And(bounds, unique),
        (after[i] == i) == (i == j),
        after[i] == i,
    )
    # desktop.Timers.after/wait_ms. now may advance past either deadline.
    now, delay, old, later = Ints("now delay old later")
    limit = 2**64 - 1
    pre = And(
        now >= 0,
        now <= later,
        later <= limit,
        delay >= 0,
        delay <= limit,
        old >= 0,
        old <= limit,
    )
    at = If(now + delay > limit, limit, now + delay)

    def timer(next_at):
        wait = If(next_at > later, next_at - later, 0)
        return And(
            next_at <= old,
            next_at <= at,
            Or(next_at == old, next_at == at),
            wait >= 0,
            wait <= limit,
            (wait == 0) == Or(old <= later, at <= later),
        )

    prove("P2 coalescing and due time", pre, timer(If(at < old, at, old)), timer(at))
    # OTApp.arrange, splitView:constrainMaxCoordinate: for a visible rail.
    w, wanted, p = Ints("w wanted p")
    rail = And(w >= 700, Or(p == 0, p == 340), Implies(p == 340, w >= 971))
    cap = If(w - 1 - 360 - p < 400, w - 1 - 360 - p, 400)
    side = If(wanted < 270, 270, If(wanted > cap, cap, wanted))

    def fits(x):
        return And(x >= 270, x <= 400, w - 1 - p - x >= 360)

    prove("P3 sidebar allocation", rail, fits(side), fits(400))
    # OTConversation.conversationFrames. Exact rational floor, width includes separator.
    available = w - 1
    raw = (available * 37) / 100
    thread = If(raw < 280, 280, If(raw > 395, 395, raw))

    def split(t):
        return And(
            t >= 280, t <= 395, available - t >= 390, (w - t) - (available - t) == 1
        )

    prove("P4 thread allocation", w >= 671, split(thread), split(395))
    # src/workspace.start_create_meeting, positive integer division.
    start, duration = Ints("start duration")
    stop = 253402300800000
    accepted = And(
        duration >= 1, duration <= 480, start >= 0, start < stop - duration * 60000
    )

    def meeting(end):
        return And(end > start / 1000, end < stop // 1000)

    prove(
        "P5 meeting interval",
        accepted,
        meeting(start / 1000 + duration * 60),
        meeting(start / 1000 + duration * 61),
    )
    # messaging.WriteQueue.pump, completion branch excluding 401 and successful outcomes.
    count, status, st = Ints("count status st")
    transient = Or(st != 1, status == 408, status == 429, status >= 500)
    attempt = count + 1
    failure = And(
        count >= 0,
        count < 4,
        status != 401,
        Not(And(st == 1, status >= 200, status < 300)),
    )

    def budget(retry):
        return And(
            Implies(retry, And(attempt < 4, transient)),
            Implies(Not(retry), Or(attempt == 4, Not(transient))),
        )

    prove(
        "P6 retry budget per failure",
        failure,
        budget(And(transient, attempt < 4)),
        budget(And(transient, attempt <= 4)),
    )
    # native/OTInspector.m mode and selectedSegment use opposite rotations.
    prove(
        "P7 search tab inverse",
        And(i >= 0, i < 3),
        ((i + 1) % 3 + 2) % 3 == i,
        ((i + 1) % 3 + 1) % 3 == i,
    )
    # native/OTApp.m ot_app_next and desktop.read_event, stable head.
    size, cap = Ints("size cap")

    def pops(c):
        return If(size <= c, 1, 0)

    prove(
        "P8 one dequeue",
        And(size > 0, size <= 2**63 - 1, cap >= 0),
        pops(cap) + If(size > cap, pops(size), 0) == 1,
        pops(cap) == 1,
    )
