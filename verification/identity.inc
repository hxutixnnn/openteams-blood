test "audit workspace equivalence classes" {
    let labels = "A,B,".split(",")
    assert labels.len() == 3
    for a in 0..3u64 {
        for t in 0..3u64 {
            let old = TeamsSession {account_id: labels[a].clone(), tenant_id: labels[t].clone()}
            let c = AuthController {tier: .VisibleSignIn, session: .Some(old.clone())}
            signin_interrupted(mut c)
            let valid = a != 2 && t != 2
            assert c.recovering() == valid
            assert (c.tier == .Offline) == valid && (c.tier == .SignedOut) == !valid
            assert c.session.is_some() == valid
            for b in 0..3u64 {
                for u in 0..3u64 {
                    let next = TeamsSession {account_id: labels[b].clone(), tenant_id: labels[u].clone()}
                    assert changed_account(.Some(old.clone()),next) == (!valid || b != a || u != t)
                    assert !changed_account(.None,next)
                }
            }
        }
    }
}
