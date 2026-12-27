test "audit snapshot truth table" {
    let c = ReadCache {directory: "",account: "A",tenant: "T"}
    for mask in 0..8u64 {
        let data = Snapshot {
            version: 1 + mask % 2
            account_id: if mask / 2 % 2 == 0 { "A" } else { "B" }
            tenant_id: if mask < 4 { "T" } else { "U" }
            rooms_snapshot: Vec.new<CachedRoom>()
            drafts: Vec.new<openteams_blood.schedule.Draft>()
            prefs: PanePrefs {}
        }
        assert matches(c,data) == (mask == 0)
    }
}
