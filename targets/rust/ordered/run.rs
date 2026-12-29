mod changes;
use changes::{Entry, Rank, Splice};
mod tape;
use tape::Tape;
fn main() {
    let cases: &[&[usize]] = include!("cases.rs");
    for xs in cases {
        let n = xs[0];
        let mut versions = vec![Tape::new((0..n).collect())];
        for (j, &i) in xs[1..].iter().enumerate() {
            versions.push(versions.last().unwrap().replace(i, 1000 + j).unwrap());
        }
        for v in versions {
            assert!(v.replace(n, 0).is_none());
            assert_eq!(v.get(n), None);
            let fork = v.replace(0, 2000);
            assert_eq!(fork.is_none(), n == 0);
            for v in std::iter::once(v).chain(fork) {
                let mode = v.credit().map_or("tree".into(), |k| k.to_string());
                println!(
                    "{mode}:{}",
                    v.values()
                        .iter()
                        .map(|v| v.to_string())
                        .collect::<Vec<_>>()
                        .join(",")
                );
            }
        }
    }

    let batches: Vec<Result<Vec<Splice<usize>>, &str>> = include!("batches.rs");
    let csv = |ns: Vec<usize>| {
        ns.iter()
            .map(usize::to_string)
            .collect::<Vec<_>>()
            .join(",")
    };
    let mut state = changes::Cache::empty();
    let (probe, log) = batches.split_first().unwrap();
    let mut history = Vec::new();
    for batch in log {
        let result = changes::execute(&state, batch.as_deref().map_err(|e| *e));
        state = result.0.clone();
        history.push(result);
    }
    for version in history {
        let fork = changes::execute(&version.0, probe.as_deref().map_err(|e| *e));
        for (next, work) in [version, fork] {
            let handles = next
                .tape
                .values()
                .iter()
                .filter_map(|v| match *v {
                    Entry::Input { handle, .. } => Some(*handle),
                    _ => None,
                })
                .collect();
            let read = |k: &str| {
                csv(next
                    .facets
                    .get(k)
                    .map(|v| (**v).clone())
                    .unwrap_or_default())
            };
            let births = csv(["x", "y", "z"]
                .iter()
                .map(|k| next.births.get(*k).copied().unwrap_or(0))
                .collect());
            let keys = (0..next.tape.len())
                .map(|i| {
                    csv(next
                        .tape
                        .at(i)
                        .unwrap()
                        .0
                        .iter()
                        .map(|d| *d as usize)
                        .collect())
                })
                .collect::<Vec<_>>()
                .join("/");
            println!(
                "{}|{}|{}|{}|{}|{}|{}|{}",
                next.revision,
                work.facets.join(","),
                work.owners.join(","),
                read("a"),
                read("b"),
                births,
                csv(handles),
                keys
            );
        }
    }
}
