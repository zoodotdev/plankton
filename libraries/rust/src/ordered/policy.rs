fn decide(width: usize, here: usize, index: usize, prior: usize) -> Option<usize> {
    let next = if usize::saturating_mul(3, usize::saturating_add(width.ilog2() as usize, 1))
        < usize::saturating_add(
            usize::saturating_sub(here, index),
            usize::saturating_sub(index, here),
        ) {
        usize::saturating_add(
            prior,
            usize::saturating_sub(
                usize::saturating_add(
                    usize::saturating_sub(here, index),
                    usize::saturating_sub(index, here),
                ),
                usize::saturating_mul(3, usize::saturating_add(width.ilog2() as usize, 1)),
            ),
        )
    } else {
        0
    };
    if next < usize::saturating_sub(usize::saturating_mul(2, width), 1) {
        Some(next)
    } else {
        None
    }
}
