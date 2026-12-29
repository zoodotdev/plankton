mod changes;

use changes::{Cache, Entry, Rank, Splice, execute};
fn input(i: usize, j: usize, value: usize) -> Entry<usize> {
    Entry::Input {
        handle: 4 * i + j,
        token: i.to_string(),
        rank: Rank::Normal,
        key: None,
        value,
    }
}
fn main() {
    for n in [64, 256, 1024] {
        let mut insert = vec![];
        for i in 0..n {
            insert.push(Entry::Owner(i.to_string(), vec![]));
            insert.extend((0..4).map(|j| input(i, j, j)));
        }
        let (start, _) = execute(
            &Cache::empty(),
            Ok(&[Splice {
                offset: 0,
                remove: 0,
                insert,
            }]),
        );
        for mode in ["near", "jump", "front", "middle", "grow", "shrink"] {
            let far = if mode == "near" { 1 } else { n - 1 };
            let resize = matches!(mode, "front" | "middle");
            let log: Vec<_> = (0..128)
                .map(|j| {
                    if mode == "grow" {
                        return [Splice {
                            offset: 1,
                            remove: 0,
                            insert: vec![input(n + j, 0, 100 + j)],
                        }];
                    }
                    if mode == "shrink" {
                        return [Splice {
                            offset: 0,
                            remove: 1,
                            insert: vec![],
                        }];
                    }
                    if resize {
                        return [Splice {
                            offset: if mode == "front" { 0 } else { 5 * n / 2 },
                            remove: j % 2,
                            insert: if j % 2 == 0 {
                                vec![input(0, 4 * n, 100 + j)]
                            } else {
                                vec![]
                            },
                        }];
                    }
                    let i = j % 2 * far;
                    [Splice {
                        offset: 5 * i + 1,
                        remove: 1,
                        insert: vec![input(i, 0, 100 + j)],
                    }]
                })
                .collect();
            let mut times = vec![];
            for r in 0..11 {
                let mut end = start.clone();
                let t = std::time::Instant::now();
                for batch in &log {
                    end = execute(&end, Ok(batch)).0;
                }
                let elapsed = t.elapsed().as_micros();
                if r >= 2 {
                    times.push(elapsed);
                }
                assert_eq!(end.revision, 129);
                if mode == "shrink" {
                    assert!(end.facets.get("0").is_none());
                    assert_eq!(end.facets.get("25").unwrap().as_slice(), [2, 3]);
                } else if mode == "grow" {
                    assert_eq!(
                        end.facets.get(&(n + 127).to_string()).unwrap().as_slice(),
                        [227]
                    );
                    assert_eq!(end.facets.get("0").unwrap().as_slice(), [0, 1, 2, 3]);
                } else if resize {
                    assert_eq!(end.facets.get("0").unwrap().as_slice(), [0, 1, 2, 3]);
                } else {
                    assert_eq!(end.facets.get("0").unwrap().as_slice(), [226, 1, 2, 3]);
                    assert_eq!(
                        end.facets.get(&far.to_string()).unwrap().as_slice(),
                        [227, 1, 2, 3]
                    );
                }
                assert_eq!(start.facets.get("0").unwrap().as_slice(), [0, 1, 2, 3]);
            }
            times.sort();
            println!("Rust {} {} {}", 5 * n, mode, times[4]);
        }
    }
}
